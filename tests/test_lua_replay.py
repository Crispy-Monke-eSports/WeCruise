import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools" / "flight_analysis"))
from load_recording import Recording
from run_lua_replay import run, encode

LUA = shutil.which("lua5.3") or shutil.which("lua5.4") or shutil.which("lua")


class TestLuaReplay(unittest.TestCase):
    @unittest.skipUnless(LUA, "Lua runtime unavailable")
    def test_recorded_pose_and_goal(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            streams = ["pose", "radar", "physics", "navigation", "control"]
            manifest = {"formatVersion": 1, "format": "jsonl", "flightId": "f", "streams": streams,
                        "segments": [{"sessionId": "s"}], "completed": True,
                        "written": {s: 1 for s in streams}}
            (root / "manifest.json").write_text(json.dumps(manifest))
            pose = dict(time=1, poseRevision=1, x=0, y=120, z=0, heading=0,
                        tilt=0, pitch=0, roll=0, pitchRate=0, rollRate=0, yawRate=0, speed=0, rate=0,
                        vxWorld=0, vyWorld=0, vzWorld=0, dt=.1, pressure=1,
                        q=dict(w=1,x=0,y=0,z=0), pivot=[20481039.5,119,20485128.5],
                        unitScale=True, poseValid=True)
            names = ["aft_0"] + [f"down_{i}" for i in range(6)] + [f"fore_{i}" for i in range(4)] + [f"{side}_{i}" for side in ("port","starboard") for i in range(3)] + ["up_0","up_1"]
            readings = {n: dict(raw=256 if not n.startswith("down") else 30,
                                range=256, kind="terrain" if n.startswith("down") else "NO RETURN") for n in names}
            payloads = [pose, dict(poseRevision=1,poseTime=1,generation=1,snapshot=dict(readings=readings,kind="terrain")),
                        dict(physics=dict(time=1,mass=13528,inertia=[[1,0,0],[0,7450000,0],[0,0,1]])),
                        dict(mission=dict(phase="CRUISE",dest=dict(x=0,z=4000,clearance=1),arrivalHeading=0),generation=1),
                        dict(time=1,goal=dict(x=0,y=120,z=4000,heading=0,travel=True,fullCruise=True),
                             health=dict(blockDrive=False,gyroFault=False,degraded=False),
                             requested=dict(M1=0,M2=0,T1=0,S1=-48,S2=-48,S3=-48,S4=-48))]
            for i,(stream,data) in enumerate(zip(streams,payloads),1):
                (root / (stream+".jsonl")).write_text(json.dumps(dict(stream=stream,flightId="f",sessionId="s",sequence=i,time=1,data=data))+"\n")
            report=run(Recording(root),root/"report.json",LUA)
            self.assertEqual(report["counts"].get("evaluationErrors",0),0,report["errorExamples"])
            self.assertEqual(report["counts"]["radarReprojected"],1)
            self.assertEqual(report["counts"]["controlReplayed"],1)
            self.assertIn("M1:newRPM",report["phases"]["CRUISE"]["measurements"])
            self.assertTrue(report["sourceValidation"]["valid"])
            self.assertEqual(report["policyReplay"]["navigation"]["contextMissing"], 1)

    @unittest.skipUnless(LUA, "Lua runtime unavailable")
    def test_policy_context_and_continuous_replay(self):
        repo = Path(__file__).resolve().parents[1]
        rows = [json.loads(line) for line in subprocess.check_output(
            [LUA, "tests/replay_policy_fixture.lua", "emit"], cwd=repo, text=True).splitlines()]
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            def recording():
                streams = sorted({row["stream"] for row in rows})
                written = {}
                for stream in streams:
                    items = [row for row in rows if row["stream"] == stream]
                    written[stream] = len(items)
                    (root / (stream + ".jsonl")).write_text("".join(json.dumps(row)+"\n" for row in items))
                (root / "manifest.json").write_text(json.dumps({
                    "formatVersion": 1, "format": "jsonl", "flightId": "fixture",
                    "streams": streams, "segments": [{"sessionId": "s"}], "completed": True, "written": written}))
                return Recording(root)
            report = run(recording(), root/"exact.json", LUA)
            self.assertEqual(report["counts"].get("evaluationErrors", 0), 0, report["errorExamples"])
            policy = report["policyReplay"]
            self.assertEqual(policy["navigation"].get("matching"), 5, policy)
            self.assertEqual(policy["safety"].get("matching"), 5, policy)
            self.assertEqual(policy["gas"].get("matching"), 5, policy)
            self.assertEqual(policy["gas"].get("targetCount"), 210, policy)
            self.assertEqual(policy["continuousNavigation"].get("matching"), 5, policy)
            self.assertEqual(policy["continuousNavigation"].get("anchors"), 2, policy)
            self.assertEqual(policy["continuousNavigation"].get("continued"), 3, policy)
            # Mismatch and missing-data paths: report rather than silently
            # borrowing the current pose or counting a fabricated success.
            nav = [row for row in rows if row["stream"] == "navigation"]
            nav[0]["data"]["replay"]["goal"]["y"] += 1
            nav[1]["data"]["replay"]["pose"]["poseRevision"] = 9999
            gas = next(row for row in rows if row["stream"] == "balloons")
            targets = gas["data"]["replay"]["targets"]
            name = next(iter(targets));targets[name] += 1
            report = run(recording(), root/"different.json", LUA)
            policy = report["policyReplay"]
            self.assertGreaterEqual(policy["navigation"].get("different", 0), 1)
            self.assertEqual(policy["navigation"].get("source pose missing"), 1)
            self.assertIn("goal.y", policy["navigation"]["firstDifference"])
            self.assertEqual(policy["gas"].get("different"), 1)
            self.assertIn("targets.", policy["gas"]["firstDifference"])

    def test_data_only_wire(self):
        self.assertEqual(encode("return os.execute('bad')")[0:1],b"s")
        with self.assertRaises(ValueError):
            encode(float("nan"))
