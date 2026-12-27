SHELL := /bin/bash
.SHELLFLAGS := -eu -o pipefail -c
.DEFAULT_GOAL := test
ifdef QUARTUS_BIN
export PATH := $(QUARTUS_BIN):$(PATH)
endif
SEED ?= 2
PROFILE ?= 129.6
DUTY ?= $(if $(filter 129.6,$(PROFILE)),60,50)
FIT_DUTY := $(if $(filter 129.6,$(PROFILE)),40,50)
LAG ?= $(if $(filter 100,$(PROFILE)),10,30)
.PHONY: firmware test socket bbu timeout model-check burst random reset stress ideal jitter peripheral guard
.PHONY: verify extended window rebuild
verify:
	cd firmware && sha256sum -c SHA256SUMS && ./se10.sh --verify && ./se07.sh --verify
extended: stream test bbu ideal burst reset stress jitter guard random peripheral window
window: model-check
	iverilog -g2012 -s window_tb -o build/window model/BBU.v rtl/pistorm.v bbu_tb.v window_tb.v
	vvp -n build/window > build/window.log && grep '^PASS synthetic window' build/window.log
firmware: extended
	@$(MAKE) rebuild QUALIFY=1
rebuild: test
	@test "$(PROFILE):$(SEED)" = 129.6:2 || { echo "SE-10 requires PROFILE=129.6 SEED=2"; exit 1; }
	@out=$$(mktemp -d build/se10-$(PROFILE).XXXXXX); echo $$out; cp rtl/pistorm.{v,qpf,qsf,sdc} socket_tb.v bbu_tb.v Makefile matrix.py clock_plan.py test_clock.py corners.tcl io.tcl LICENSE "$$out/"; cd "$$out"; \
	python3 clock_plan.py $(PROFILE) --sdc pistorm.sdc; cp duty$(FIT_DUTY).sdc pistorm.sdc; \
	if [[ $(PROFILE) == 129.6 ]]; then printf '\nset_global_assignment -name SEED $(SEED)\n' >> pistorm.qsf; fi; \
	quartus_sh --flow compile pistorm > compile.log 2>&1 || { tail -20 compile.log; exit 1; }; \
	grep 'EPM240T100C5' output_files/pistorm.fit.summary; grep 'Total logic elements' output_files/pistorm.fit.summary; \
	grep -A1 'Slow Model Setup' output_files/pistorm.sta.summary; \
	awk '/^Type .*PI_CLK/{kind=$$5} /^Slack/{if ($$3 !~ /^[0-9]+[.][0-9]+$$/) exit 1; seen[kind]=1; kind=""} END {if (!seen["Setup"] || !seen["Hold"]) exit 1}' output_files/pistorm.sta.summary; \
	if grep 'Critical Warning' compile.log; then exit 1; fi; \
	if [[ $(PROFILE) == 129.6 ]]; then quartus_sta -t corners.tcl > corners.log; awk '/^CHECK /{if ($$5<=0)exit 1; n++} END{if(n!=12)exit 1}' corners.log; if grep 'Critical Warning' corners.log; then exit 1; fi; fi; \
	quartus_sta -t io.tcl $$(python3 clock_plan.py $(PROFILE) --duty $(FIT_DUTY)) > io.log; if grep "Critical Warning" io.log; then exit 1; fi; grep -m1 M68K_AS_n fitted-io.txt; \
	if [[ "$(QUALIFY)" == 1 ]]; then (cd ../.. && python3 test-u3.py "$$out/fitted-io.txt" && python3 matrix.py $(PROFILE) fitted "$$out/fitted-io.txt") | tee fitted.log; fi; \
	quartus_cpf -c -q 100KHz -g 3.3 -n p output_files/pistorm.pof se10-$(PROFILE)MHz.svf > cpf.log; test -s se10-$(PROFILE)MHz.svf; \
	diff -u <(grep -v '^!' ../../firmware/se10-129.6MHz.svf) <(grep -v '^!' se10-129.6MHz.svf) > commands.diff || { echo "SVF commands differ, see $$out/commands.diff"; exit 1; }; \
	sha256sum pistorm.{v,qpf,qsf,sdc} duty*.sdc socket_tb.v bbu_tb.v Makefile *.py *.tcl *.log fitted-io.txt LICENSE output_files/pistorm.{pof,sta.summary,fit.summary} se10-$(PROFILE)MHz.svf > SHA256SUMS; sha256sum -c SHA256SUMS
test: verify socket
	@python3 test_clock.py
model-check:
	@mkdir -p build; printf '%s\n' '4d36b999853006299e907a1c3a9767ea9a5fb906bd5e4b5a43c6b77ac3d59658  model/BBU.v' | sha256sum -c -
bbu burst random reset ideal stress jitter peripheral guard: model-check
	@python3 matrix.py $(PROFILE) $@
timeout: model-check
	@read period high < <(python3 clock_plan.py $(PROFILE) --duty $(DUTY)); low=$$(awk "BEGIN {printf \"%.3f\", $$period-$$high}"); \
	out=build/timeout-$(PROFILE)-$(DUTY)-$(LAG); iverilog -g2012 -s bbu_tb -Pbbu_tb.HIGH_NS=$$high -Pbbu_tb.LOW_NS=$$low -Pbbu_tb.LAG=$(LAG) -o $$out model/BBU.v rtl/pistorm.v bbu_tb.v; \
	vvp -n $$out +full | tee $$out.log; grep -qx 'PASS full BBU timeout and RAM recovery' $$out.log; grep -q '^PASS BBU lag=' $$out.log
socket:
	@mkdir -p build; for h in 2.5 3.333 3.75 3.858 4.0 4.630 5.0; do for p in {0..9}; do \
	iverilog -g2012 -s socket_tb -Psocket_tb.PHASE=$$p -Psocket_tb.HALF=$$h -o build/t-$(PROFILE)-$$h-$$p rtl/pistorm.v socket_tb.v; \
	vvp -n build/t-$(PROFILE)-$$h-$$p > build/t-$(PROFILE)-$$h-$$p.log && grep '^PASS' build/t-$(PROFILE)-$$h-$$p.log || { cat build/t-$(PROFILE)-$$h-$$p.log; exit 1; }; done; done

.PHONY: stream
stream: model-check
	@for phase in 0 3 6; do \
	  iverilog -g2012 -s bbu_tb -Pbbu_tb.NEW=1 -Pbbu_tb.PHASE=$$phase -Pbbu_tb.LAG=30 -Pbbu_tb.HIGH_NS=3.858 -Pbbu_tb.LOW_NS=3.858 -Pbbu_tb.JITTER_NS=0.05 -o build/stream$$phase model/BBU.v rtl/pistorm.v stream_tb.v; \
	  vvp -n build/stream$$phase | tee build/stream$$phase.log; grep -q '^PASS tails' build/stream$$phase.log; \
	done
