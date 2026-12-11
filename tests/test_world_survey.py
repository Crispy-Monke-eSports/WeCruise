"""Offline Sable decoder invariants; real save is intentionally not committed."""
import gzip
import struct
import sys
import unittest
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"tools"/"flight_analysis"))
from survey_world import active_records, nbt, unpack_palette


class SurveyTest(unittest.TestCase):
    def test_only_active_sectors(self):
        def record(value):
            blob = gzip.compress(b"\x0a\x00\x00\x03\x00\x01v"+struct.pack(">i",value)+b"\x00")
            raw=struct.pack(">I",len(blob)+1)+b"\x00"+blob
            return raw.ljust(4096,b"\x00")
        header=bytearray(4096)
        header[:4]=b"\x00\x00\x02\x01"
        self.assertEqual(list(active_records(bytes(header)+record(99)+record(7))),[(2,{"v":7})])

    def test_palette_padding(self):
        palette=[{"Name":str(i)} for i in range(17)]
        # 5 bits, 12 entries per long, not a continuous bit stream.
        data=[0]*342
        data[0]=16<<55
        data[1]=7
        out=unpack_palette({"palette":palette,"data":data})
        self.assertEqual((out[11]["Name"],out[12]["Name"]),("16","7"))
        with self.assertRaises(ValueError):
            unpack_palette({"palette":palette,"data":[0]})

    def test_truncated_nbt(self):
        with self.assertRaises(ValueError):
            nbt(b"\x0a\x00\x00\x03")


if __name__=="__main__":
    unittest.main()
