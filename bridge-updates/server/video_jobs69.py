"""Durable, private, free-quota-only Kaggle video jobs; small stdin/stdout RPC.

Run workers separately from voice/AR. A timeout while submitting is reconciled,
never replayed. Only the prompt and this renderer are uploaded, not local files.
"""
from __future__ import annotations
import contextlib
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import time
import uuid

BASE = Path(os.environ.get("JARVIS_VIDEO_JOBS", str(Path(__file__).resolve().parents[1] / "private/video-jobs69")))
TERMINAL = {"complete", "failed", "cancelled"}
LABELS = {"queued": "Na fila", "submitting": "Enviando ao Kaggle", "installing": "Preparando a GPU",
    "loading_text": "Carregando interpretação", "encoding_prompt": "Interpretando a cena",
    "loading_video": "Carregando o modelo", "rendering": "Renderizando", "decoding": "Finalizando os quadros",
    "saving": "Criando o MP4", "downloading": "Baixando o vídeo", "complete": "Vídeo pronto",
    "failed": "A geração não terminou", "submission_unknown": "Conferindo o envio", "hardware": "GPU iniciada"}


def atomic(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_name(path.name + "." + uuid.uuid4().hex + ".tmp")
    temporary.write_text(json.dumps(data, ensure_ascii=False), "utf-8")
    temporary.replace(path)


def ident(value):
    return str(uuid.UUID(str(value)))


def directory(job_id):
    return BASE / ident(job_id)


def read(job_id):
    return json.loads((directory(job_id) / "state.json").read_text("utf-8"))


def save(state, **updates):
    state.update(updates, updated_at=time.time())
    atomic(directory(state["id"]) / "state.json", state)


def public(state):
    state = dict(state)
    progress = directory(state["id"]) / "progress.json"
    if state["stage"] not in TERMINAL and state["stage"] != "downloading" and progress.exists():
        try:
            e = json.loads(progress.read_text("utf-8"))
            if e["stage"] == "complete":
                # Rendering is done, but the local MP4 has not passed download
                # and checksum validation yet. Never flash back to "queued".
                state.update(stage="downloading",eta_seconds=None,eta_measured=False)
            if e["stage"] not in {"complete", "failed"}:
                state.update(stage=e["stage"], updated_at=e["at"])
                for key in ("step", "gpu"):
                    if key in e: state[key] = e[key]
                if e.get("remaining_seconds") is not None and time.time()-e["at"]<300:
                    state.update(eta_seconds=e["remaining_seconds"], eta_at=e["at"], eta_measured=True)
                elif time.time()-e["at"]>=300:
                    state.update(eta_seconds=None,eta_measured=False)
        except (ValueError, KeyError, OSError): pass
    result = {key: state[key] for key in ("id", "stage", "created_at", "updated_at", "width", "height", "fps", "frames", "steps", "step", "eta_seconds", "eta_measured", "error", "bytes", "sha256", "model", "gpu") if key in state}
    result["label"] = LABELS.get(state["stage"], "Preparando")
    if state.get("eta_at") and result.get("eta_seconds") is not None:
        result["eta_seconds"] = max(0, round(result["eta_seconds"] - (time.time() - state["eta_at"])))
    return result


def sdk():
    candidate = os.environ.get("JARVIS_KAGGLE_SDK") or str(Path.home() / "AppData/Local/Programs/Polli/station/kaggle-runtime")
    if Path(candidate).is_dir():
        sys.path.insert(0, candidate)
    from kaggle.api.kaggle_api_extended import KaggleApi
    api = KaggleApi()
    with contextlib.redirect_stdout(sys.stderr):
        api.authenticate()
    owner = api.get_config_value(api.CONFIG_NAME_USER)
    if not owner or not re.fullmatch(r"[a-z0-9_-]{3,40}", owner):
        raise ValueError("KAGGLE_AUTH_REQUIRED")
    return api, owner


def quota(api):
    with api.build_kaggle_client() as client:
        q = client.kernels.kernels_api_client.get_accelerator_quota_statistics().gpu_quota
    if q is None or q.total_time_allowed is None or q.time_used is None or q.time_reserved is None:
        raise ValueError("QUOTA_UNKNOWN")
    if q.is_pay_to_scale_enabled:
        raise ValueError("DISABLE_PAID_SCALING_FIRST")
    return max(0, (q.total_time_allowed - q.time_used - q.time_reserved).total_seconds())


def launch(job_id):
    BASE.mkdir(parents=True, exist_ok=True)
    with (directory(job_id) / "worker.log").open("a", encoding="utf-8") as log:
        # Kaggle writes its notebook log using the interpreter's default text
        # encoding. Windows cp1252 cannot represent the model progress glyphs.
        subprocess.Popen([sys.executable, "-X", "utf8", "-u", __file__, "--run", ident(job_id)],
            stdin=subprocess.DEVNULL, stdout=log, stderr=log,
            creationflags=(getattr(subprocess, "CREATE_NO_WINDOW", 0) | getattr(subprocess, "CREATE_NEW_PROCESS_GROUP", 0)))


@contextlib.contextmanager
def lock(path, blocking=False):
    path.parent.mkdir(parents=True, exist_ok=True)
    f = path.open("a+b")
    # Windows denies even reads of a byte held by another worker. Check size
    # without reading that byte so reconnects can lose the lock cleanly.
    if os.fstat(f.fileno()).st_size == 0:
        f.write(b"0"); f.flush()
    acquired = False
    try:
        if os.name == "nt":
            import msvcrt
            while True:
                try:
                    f.seek(0); msvcrt.locking(f.fileno(), msvcrt.LK_NBLCK, 1); acquired = True; break
                except OSError:
                    if not blocking: break
                    time.sleep(2)
        else:
            import fcntl
            try:
                fcntl.flock(f, fcntl.LOCK_EX | (0 if blocking else fcntl.LOCK_NB)); acquired = True
            except BlockingIOError: pass
        yield acquired
    finally:
        if acquired:
            if os.name == "nt":
                f.seek(0); msvcrt.locking(f.fileno(), msvcrt.LK_UNLCK, 1)
            else: fcntl.flock(f, fcntl.LOCK_UN)
        f.close()


def submit(owner, prompt, request_id=None, portrait=False):
    owner = ident(owner)
    prompt = str(prompt).strip()
    if not 8 <= len(prompt) <= 1800 or any(ord(c) < 32 and c not in "\n\t" for c in prompt):
        raise ValueError("PROMPT_INVALID")
    job_id = ident(request_id or uuid.uuid4())
    BASE.mkdir(parents=True, exist_ok=True)
    with lock(BASE / "submit.lock", blocking=True):
        if (directory(job_id) / "state.json").exists():
            old = read(job_id)
            if old["owner"] != owner or old["prompt"] != prompt:
                raise ValueError("REQUEST_ID_CONFLICT")
            return public(old)
        active = [json.loads(p.read_text("utf-8")) for p in BASE.glob("*/state.json")]
        if sum(s["stage"] not in TERMINAL for s in active) >= 3:
            raise ValueError("QUEUE_FULL")
        width, height = (704, 1280) if portrait else (1280, 704)
        state = {"id": job_id, "owner": owner, "prompt": prompt, "stage": "queued",
            "created_at": time.time(), "updated_at": time.time(), "width": width, "height": height,
            "frames": 121, "fps": 24, "steps": 50, "seed": 42, "step": 0,
            "model": "Wan2.2 TI2V 5B", "eta_seconds": None, "eta_measured": False}
        save(state)
    launch(job_id)
    return public(state)


def events(log):
    # SDK logs can be a JSON array of stdout envelopes. Never expose raw logs.
    try:
        parsed = json.loads(log)
        if isinstance(parsed, list):
            log = "\n".join(str(v.get("data", "")) for v in parsed if isinstance(v, dict))
    except (ValueError, TypeError): pass
    found = []
    for line in log.splitlines():
        if "JARVIS_VIDEO69=" not in line: continue
        try:
            value = json.loads(line.split("JARVIS_VIDEO69=", 1)[1])
            if isinstance(value, dict) and value.get("stage") in LABELS:
                found.append(value)
        except ValueError: pass
    return found


def apply_event(state, event):
    stage = event["stage"]
    if stage == "complete": stage = "downloading"
    changes = {"stage": stage}
    for k in ("step", "gpu"):
        if k in event: changes[k] = event[k]
    remaining = event.get("remaining_seconds")
    if stage == "rendering" and isinstance(remaining, (float, int)) and remaining >= 0:
        changes.update(eta_seconds=round(remaining), eta_at=time.time(), eta_measured=True)
    elif stage != state.get("stage"):
        changes.update(eta_seconds=None, eta_measured=False)
    save(state, **changes)


def capture_progress(job_id):
    with lock(directory(job_id) / "logs.lock") as acquired:
        if not acquired: return
        api, _ = sdk()
        state = read(job_id)
        if not state.get("ref"): return
        while time.time()-state["created_at"]<14*3600:
            if read(job_id)["stage"] in TERMINAL:return
            try:
                for item in api.kernels_logs_stream(state["ref"]):
                    if read(job_id)["stage"] in TERMINAL: return
                    # SSE messages are records; some omit the trailing newline.
                    for value in events(str(item.get("data", ""))):
                        progress=directory(job_id)/"progress.json"
                        if progress.exists():
                            try:
                                old=json.loads(progress.read_text("utf-8"))
                                # Reconnecting replays log history; never rewind.
                                if old.get("at",0)>=value.get("at",0):continue
                                if old.get("gpu") and "gpu" not in value:value["gpu"]=old["gpu"]
                            except (ValueError,OSError):pass
                        atomic(directory(job_id) / "progress.json", value)
            except Exception:
                # Kaggle may end its SSE connection before the GPU job ends.
                # Reconnect only to the log stream, never submit the video again.
                pass
            time.sleep(15)


def worker(job_id):
    with lock(directory(job_id) / "worker.lock") as acquired:
        if not acquired: return
        state = read(job_id)
        if state["stage"] in TERMINAL: return
        with lock(BASE / "gpu.lock", blocking=True):
            try:
                api, account = sdk()
                if state.get("account") and state["account"] != account:
                    raise ValueError("KAGGLE_ACCOUNT_CHANGED")
                ref = state.get("ref") or account + "/jarvis-video-" + uuid.UUID(job_id).hex
                if not state.get("ref"):
                    remaining = quota(api)
                    if remaining < 1800: raise ValueError("FREE_GPU_QUOTA_LOW")
                    folder = directory(job_id) / "kernel"
                    folder.mkdir(parents=True, exist_ok=True)
                    payload = {k:state[k] for k in ("prompt", "width", "height", "frames", "fps", "steps", "seed")}
                    payload["job_id"] = state["id"]
                    source = Path(__file__).with_name("kaggle_video69.py").read_text("utf-8")
                    (folder / "render.py").write_text("JARVIS_REQUEST = " + repr(payload) + "\n" + source, "utf-8")
                    atomic(folder / "kernel-metadata.json", {"id": ref, "title": "Jarvis Video " + uuid.UUID(job_id).hex,
                        "code_file": "render.py", "language": "python", "kernel_type": "script", "is_private": True,
                        "enable_gpu": True, "enable_internet": True, "dataset_sources": [], "kernel_sources": [],
                        "competition_sources": [], "model_sources": []})
                    # The durable receipt precedes the network mutation. An ambiguous
                    # timeout is checked against this unique notebook, never resubmitted.
                    save(state, ref=ref, account=account, stage="submitting", submitted_at=time.time())
                    try:
                        result = api.kernels_push(str(folder), timeout=str(min(43200, int(remaining - 600))), acc="NvidiaTeslaT4")
                        if result is None or result.error: raise ValueError("KAGGLE_SUBMIT_REJECTED")
                        save(state, version=result.version_number, stage="queued")
                    except Exception:
                        save(state, stage="submission_unknown")
                consecutive_errors = 0
                import threading
                threading.Thread(target=capture_progress, args=(job_id,), daemon=True).start()
                while True:
                    try:
                        remote = api.kernels_status(ref)
                        status = re.sub(r"[^a-z]", "", getattr(remote.status, "name", str(remote.status)).lower())
                        consecutive_errors = 0
                        try:
                            parsed = events(api.kernels_logs(ref))
                            if parsed: apply_event(state, parsed[-1])
                        except Exception: pass
                        if status in {"error", "failed", "cancelled", "canceled"}:
                            raise ValueError("GPU_RENDER_FAILED")
                        if status in {"complete", "completed"}:
                            save(state, stage="downloading", eta_seconds=None)
                            out = directory(job_id) / "output"
                            out.mkdir(exist_ok=True)
                            api.kernels_output(ref, path=str(out), file_pattern=r"(^|/)(result\.mp4|result\.json)$", quiet=True)
                            video = out / "result.mp4"
                            report = json.loads((out / "result.json").read_text("utf-8"))
                            if report["job_id"] != job_id or not 1000 <= video.stat().st_size <= 80 * 1024**2:
                                raise ValueError("INVALID_VIDEO_OUTPUT")
                            digest = hashlib.sha256(video.read_bytes()).hexdigest()
                            if digest != report["sha256"] or video.read_bytes()[4:8] != b"ftyp":
                                raise ValueError("INVALID_VIDEO_CHECKSUM")
                            save(state, stage="complete", bytes=video.stat().st_size, sha256=digest,
                                 finished_at=time.time(), step=state["steps"], eta_seconds=0)
                            return
                    except ValueError as exc:
                        if str(exc).startswith(("GPU_RENDER_", "INVALID_VIDEO_")): raise
                        consecutive_errors += 1
                    except Exception:
                        consecutive_errors += 1
                    if consecutive_errors >= 60:
                        # Keep the receipt resumable; the remote job may still run.
                        save(state, connection_pending=True)
                        return
                    if time.time() - state.get("submitted_at", time.time()) > 14 * 3600:
                        raise ValueError("GPU_SESSION_EXPIRED")
                    time.sleep(20)
            except Exception as exc:
                code = str(exc) if isinstance(exc, ValueError) and re.fullmatch(r"[A-Z_]+", str(exc)) else type(exc).__name__
                save(state, stage="failed", error=code, eta_seconds=None)


def handle(request):
    action = request.get("action")
    if action == "check":
        api, owner = sdk()
        return {"ok": True, "account": owner, "free_gpu_seconds": quota(api)}
    owner = ident(request["owner"])
    if action == "submit":
        return {"ok": True, "job": submit(owner, request["prompt"], request.get("request_id"), request.get("portrait") is True)}
    if action in {"list", "recover"}:
        states = [json.loads(p.read_text("utf-8")) for p in BASE.glob("*/state.json")]
        if action == "recover":
            for state in states:
                if state["owner"] == owner and state["stage"] not in TERMINAL:
                    launch(state["id"])
        return {"ok": True, "jobs": [public(s) for s in sorted(states, key=lambda s:s["created_at"], reverse=True) if s["owner"] == owner][:12]}
    if action in {"status", "chunk"}:
        state = read(request["job_id"])
        if state["owner"] != owner: raise ValueError("NOT_FOUND")
        if action == "status": return {"ok": True, "job": public(state)}
        if state["stage"] != "complete": raise ValueError("VIDEO_NOT_READY")
        offset = request.get("offset", 0)
        if type(offset) is not int or offset < 0 or offset >= state["bytes"] or offset % 192000:
            raise ValueError("OFFSET_INVALID")
        with (directory(state["id"]) / "output/result.mp4").open("rb") as f:
            f.seek(offset); data = f.read(192000)
        import base64
        return {"ok": True, "id": state["id"], "offset": offset, "total": state["bytes"],
            "sha256": state["sha256"], "part": base64.b64encode(data).decode("ascii")}
    raise ValueError("ACTION_INVALID")


if __name__ == "__main__":
    if len(sys.argv) == 3 and sys.argv[1] == "--run":
        worker(ident(sys.argv[2]))
    elif len(sys.argv) == 3 and sys.argv[1] == "--logs":
        capture_progress(ident(sys.argv[2]))
    else:
        try:
            request = json.loads(sys.stdin.read(12000))
            with contextlib.redirect_stdout(sys.stderr): result = handle(request)
            print(json.dumps(result, ensure_ascii=False), flush=True)
        except Exception as exc:
            code = str(exc) if isinstance(exc, ValueError) and re.fullmatch(r"[A-Z_]+", str(exc)) else type(exc).__name__
            print(json.dumps({"ok": False, "error": code}), flush=True)
