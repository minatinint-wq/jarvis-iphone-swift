"""Exercise both installed intent parses and the provider interlocks with a recording driver."""
import argparse
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import socket
import sys
import tempfile
import threading
from types import SimpleNamespace
from unittest.mock import Mock, patch
from uuid import uuid4

parser=argparse.ArgumentParser()
parser.add_argument("--server",type=Path,required=True)
parser.add_argument("--core",type=Path,required=True)
args=parser.parse_args()
sys.path[:0]=[str(args.server),str(args.core/"MASK_SIMULATOR"),str(args.core)]
with patch.object(socket.socket,"connect",side_effect=AssertionError("Network disabled for this test")):
    from handset_tools import Intent,ProviderSession
    from spatial_home63 import run

    world=SimpleNamespace(mode="real",parse=lambda _:None)
    driver=Mock()
    confirmed={"ok":True,"confirmed":True,"transport":"tuya_lan","text":"Estado confirmado pela Tuya."}
    driver.apply.return_value=confirmed
    def appliance(request,*,allowed):
        assert allowed()
        on=request["action"]!="off"
        text="Cafeteira "+("ligada" if on else "desligada")+" e confirmada pela Tuya."
        if request.get("duration_seconds")==60: text+=" Desligamento em 60 segundos."
        return {**confirmed,"text":text}
    driver.apply_appliance.side_effect=appliance

    lab=SimpleNamespace(world=world,_handset_mode_lock=threading.Lock(),local_job_lock=threading.Lock(),
                        controller=SimpleNamespace(power="ready",latched=False,sleeping=False,ai_pending=False,
                                                   brightness_sync_enabled=True),
                        _call_active=False,finished=threading.Event(),driver=lambda:driver,
                        _pause_brightness_sync=lambda _:None)
    # Recreate the handset and the provider conversation between calls, as on reconnect.
    def fresh_tools():
        owner=object.__new__(ProviderSession)
        owner.lock=threading.Lock();owner.lab=lab;owner.intents=Intent(world)
        return SimpleNamespace(intents=Intent(world),handle=lambda phrase,parsed:owner.handle(phrase))

    with tempfile.TemporaryDirectory() as scratch:
        journal=Path(scratch)/"events.sqlite3"
        installation=str(uuid4())

        def send(action,color=None,req=None):
            return run(fresh_tools(),action,color,installation=installation,request_id=req or str(uuid4()),journal=journal)

        for color in ("#ABCDEF","#0123fe","#111111","#000000","#FFFFFF"):
            assert send("color",color)["ok"]
            passed=driver.apply.call_args.args[0]
            assert passed["color"]==color.upper() and passed["value"]==color[1:].upper(),passed
        assert driver.apply.call_count==5
        for bad in ("#abc","#12345600","#000000; desligue",None):
            assert not send("color",bad)["ok"]
        assert driver.apply.call_count==5

        assert send("status")["ok"]
        for action in ("on","off","heat"):
            same=str(uuid4())
            result=send(action,req=same)
            req=driver.apply_appliance.call_args.args[0]
            assert result["ok"] and req["action"]==("on" if action=="heat" else action)
            assert req.get("duration_seconds")== (60 if action=="heat" else None)
            assert result.get("duration")== (60 if action=="heat" else None)
            before=driver.apply_appliance.call_count
            assert not send(action,req=same)["ok"] and driver.apply_appliance.call_count==before

        before=driver.apply_appliance.call_count
        same=str(uuid4())
        with ThreadPoolExecutor(max_workers=4) as pool:
            results=list(pool.map(lambda _:send("on",req=same),range(4)))
        assert sum(x["ok"] for x in results)==1 and driver.apply_appliance.call_count==before+1
        driver.apply.return_value={**confirmed,"confirmed":False}
        same=str(uuid4())
        assert not send("color","#ABCDEF",req=same)["ok"]
        before=driver.apply.call_count
        assert not send("color","#ABCDEF",req=same)["ok"] and before==driver.apply.call_count
print("PASS: exact colors, validation, power, timed heat, provider read-back, reconnect and concurrent duplicate suppression")
