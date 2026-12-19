import unittest
import clock_plan as cp


class ClockTests(unittest.TestCase):
    def test_dividers(self):
        self.assertEqual(cp.divider(648, '129.6'), 5)
        self.assertEqual(cp.divider(648, '108'), 6)
        self.assertEqual(cp.divider(1000, '125'), 8)
        with self.assertRaises(ValueError):
            cp.divider(648, '125')

    def test_report(self):
        line = '[PSMAC:GPIO] CPLD clock on GPIO 4: PLLC_PER 648 MHz / 4 = 162 MHz (not the usual divider)'
        self.assertEqual(cp.parse(line), (648,4))
        for text in ('',line.replace('162','160'),line+'\n'+line.replace('/ 4 = 162','/ 6 = 108')):
            with self.assertRaises(ValueError):
                cp.parse(text)

    def test_sdc(self):
        self.assertEqual(cp.wave('129.6',40), (7.716,3.086))
        self.assertEqual(cp.wave('108',50), (9.259,4.629))
        with self.assertRaises(ValueError):
            cp.wave('129.6',0)


if __name__ == '__main__':
    unittest.main()
