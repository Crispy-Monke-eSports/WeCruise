"""Offline Sable decoder invariants; real save is intentionally not committed."""
import gzip
import struct
import sys
import unittest
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"tools"/"flight_analysis"))
from survey_world import active_records, nbt, unpack_palette, block_pos, rotor_envelope, contact_clearance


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

    def test_signed_block_pos_and_rotor_envelope(self):
        def bp(x, y, z):
            return ((x & 0x3ffffff) << 38) | ((z & 0x3ffffff) << 12) | (y & 4095)
        self.assertEqual(block_pos(bp(-3,-1,2)),(-3,-1,2))
        entity={"Axis":"Y","Contraption":{"Anchor":[0,1,0],"Blocks":{"BlockList":[{"Pos":bp(-2,0,1)},{"Pos":bp(0,0,0)}]}}}
        env=rotor_envelope(entity,[0,0,0])
        self.assertEqual(env,{"axis":2,"radiusSquared":8.5,"axialMin":.5,"axialMax":1.5,"cells":2})

    def test_local_contact_not_global_bounding_box(self):
        # The global box has a distant extremity in X, but the contact is
        # at a different Z. The local cube/rotor support preserves that.
        blocks={(0,0,0):{},(-20,0,30):{}}
        pose={"x":0,"y":0,"z":0,"q":{"w":1,"x":0,"y":0,"z":0},"pivot":[0,0,0]}
        rotors={"r":{"mount":[-20,0,30],"axis":2,"radiusSquared":4,"axialMin":.5,"axialMax":1.5}}
        result=contact_clearance(blocks,rotors,[0,0,0],pose,[-10,0,0])
        self.assertEqual(result["staticLowerBound"],9)
        self.assertGreater(result["rotorLowerBound"],20)
        self.assertFalse(result["usableForMotion"])

    def test_truncated_nbt(self):
        with self.assertRaises(ValueError):
            nbt(b"\x0a\x00\x00\x03")


if __name__=="__main__":
    unittest.main()
