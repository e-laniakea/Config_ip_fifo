"""Regression for report validation. Does not update any published CSV."""
import csv
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

import compare


class MetricsCheck(unittest.TestCase):
    def setUp(self):
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.path = Path(tmp.name)/'uvm_depth_metrics.csv'
        self.rows = [['case_name','core','pdf_min_depth','fifo_depth','peak_live_occ',
                      'first_lat_ns','burst_dur_ns','wr_words','rd_words']]
        for name, minimum, depth, words in zip(compare.CASE_SHORT_LABELS, (45,83,1,20,1,60,32,75),
                (64,128,16,32,16,64,64,128), (120,120,120,120,120,120,160,100)):
            self.rows.append([name, 'Config_ip_fifo', minimum, depth, minimum, 100, 2000, words, words])

    def load(self):
        with self.path.open('w', newline='') as f:
            csv.writer(f).writerows(self.rows)
        return compare.load_depth_csv(self.path)

    def test_complete(self):
        self.assertEqual(len(self.load()), 8)

    def test_missing(self):
        self.rows.pop()
        self.assertRaises(ValueError, self.load)

    def test_duplicate(self):
        self.rows.append(self.rows[1])
        self.assertRaises(ValueError, self.load)

    def test_bad_parameters_counts_latency_or_source(self):
        for column, bad in [(1,'unknown'),(2,1),(3,16),(4,99),(5,'nan'),(6,0),(7,99),(8,99)]:
            with self.subTest(column=column):
                old = self.rows[1][column]
                self.rows[1][column] = bad
                self.assertRaises(ValueError, self.load)
                self.rows[1][column] = old


if __name__ == '__main__':
    unittest.main()
