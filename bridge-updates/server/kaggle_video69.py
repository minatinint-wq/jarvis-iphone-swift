"""Private Kaggle video renderer. This file alone is sent to the GPU notebook.

No credentials, room scans or desktop files are embedded in the notebook.
"""
import gc
import json
import os
from pathlib import Path
import subprocess
import sys
import time

MODEL = "Wan-AI/Wan2.2-TI2V-5B-Diffusers"
PREFIX = "JARVIS_VIDEO69="


def event(stage, **fields):
    print(PREFIX + json.dumps({"stage": stage, "at": time.time(), **fields}), flush=True)


def render(request):
    import torch
    from diffusers import AutoencoderKLWan, WanPipeline, WanTransformer3DModel, UniPCMultistepScheduler
    from transformers import AutoTokenizer, UMT5EncoderModel
    from diffusers.utils import export_to_video

    if not torch.cuda.is_available():
        raise RuntimeError("GPU_NOT_AVAILABLE")
    event("hardware", gpu=torch.cuda.get_device_name(0),
          vram_gib=round(torch.cuda.get_device_properties(0).total_memory / 1024**3, 1),
          gpu_count=torch.cuda.device_count(), model=MODEL)
    torch.set_num_threads(min(4, os.cpu_count() or 2))
    # T4 does not have native bfloat16. The large text encoder runs separately
    # in float32 on CPU, then is freed before loading the video transformer.
    event("loading_text")
    tokenizer = AutoTokenizer.from_pretrained(MODEL, subfolder="tokenizer")
    encoder = UMT5EncoderModel.from_pretrained(MODEL, subfolder="text_encoder",
        torch_dtype=torch.float32, low_cpu_mem_usage=True)
    scheduler = UniPCMultistepScheduler.from_pretrained(MODEL, subfolder="scheduler")
    text_pipe = WanPipeline(tokenizer=tokenizer, text_encoder=encoder,
        scheduler=scheduler, vae=None, transformer=None)
    event("encoding_prompt")
    with torch.inference_mode():
        positive, negative = text_pipe.encode_prompt(request["prompt"],
            negative_prompt="blurry, flicker, low quality, deformed, distorted, text, watermark, still image",
            device=torch.device("cpu"), dtype=torch.float32, max_sequence_length=512)
    positive, negative = positive.half(), negative.half()
    del text_pipe, encoder, tokenizer
    gc.collect()

    event("loading_video")
    transformer = WanTransformer3DModel.from_pretrained(MODEL, subfolder="transformer",
        torch_dtype=torch.float16, low_cpu_mem_usage=True)
    vae = AutoencoderKLWan.from_pretrained(MODEL, subfolder="vae", torch_dtype=torch.float32)
    vae.enable_tiling()
    pipe = WanPipeline(tokenizer=None, text_encoder=None, transformer=transformer,
        scheduler=scheduler, vae=vae, expand_timesteps=True)
    transformer.enable_group_offload(onload_device=torch.device("cuda:0"),
        offload_device=torch.device("cpu"), offload_type="block_level",
        num_blocks_per_group=1, use_stream=False)
    # Only one group is resident; two T4s are never treated as a single 32GB GPU.
    steps = request["steps"]
    started = time.monotonic()
    event("rendering", step=0, steps=steps)

    def progress(_pipe, index, _timestep, tensors):
        elapsed = time.monotonic() - started
        done = index + 1
        # Warm-up is excluded from the first reliable estimate.
        estimate = round(elapsed / done * (steps - done)) if done >= 3 else None
        event("rendering", step=done, steps=steps, elapsed=round(elapsed),
              remaining_seconds=estimate)
        return tensors

    with torch.inference_mode():
        latents = pipe(prompt_embeds=positive, negative_prompt_embeds=negative,
            width=request["width"], height=request["height"], num_frames=request["frames"],
            num_inference_steps=steps, guidance_scale=5.0,
            generator=torch.Generator(device="cpu").manual_seed(request["seed"]),
            output_type="latent", callback_on_step_end=progress).frames
        # Free the transformer before decoding the full-resolution frames.
        pipe.transformer = None
        del transformer
        gc.collect()
        torch.cuda.empty_cache()
        event("decoding")
        vae.to("cuda:0")
        latents = latents.to(device="cuda:0", dtype=vae.dtype)
        mean = torch.tensor(vae.config.latents_mean, device=latents.device).view(1, -1, 1, 1, 1)
        std = torch.tensor(vae.config.latents_std, device=latents.device).view(1, -1, 1, 1, 1)
        decoded = vae.decode(latents * std + mean, return_dict=False)[0]
        frames = pipe.video_processor.postprocess_video(decoded, output_type="np")[0]
    import numpy as np
    if not np.isfinite(frames).all() or float(np.std(frames)) < 0.001:
        raise RuntimeError("INVALID_VIDEO_FRAMES")
    event("saving")
    destination = Path("/kaggle/working/result.mp4")
    export_to_video(frames, str(destination), fps=request["fps"], quality=9)
    import hashlib
    result = {"model": MODEL, "job_id": request["job_id"], "frames": len(frames),
        "width": request["width"], "height": request["height"], "fps": request["fps"],
        "steps": steps, "seed": request["seed"], "bytes": destination.stat().st_size,
        "sha256": hashlib.sha256(destination.read_bytes()).hexdigest()}
    Path("/kaggle/working/result.json").write_text(json.dumps(result), "utf-8")
    event("complete", **result)


def bootstrap(request):
    os.environ.update(HF_HOME="/kaggle/temp/jarvis-video69-hf", HF_HUB_DISABLE_TELEMETRY="1",
        PIP_NO_CACHE_DIR="1", TOKENIZERS_PARALLELISM="false", PYTHONUNBUFFERED="1")
    event("installing")
    # Kaggle's ephemeral image may omit ensurepip; install into the disposable
    # notebook environment instead of attempting to create a broken venv.
    env = Path("/kaggle/temp/jarvis-video69")
    env.mkdir(parents=True, exist_ok=True)
    python = sys.executable
    subprocess.run([python, "-m", "pip", "install", "--quiet", "--no-cache-dir",
        "diffusers==0.36.0", "transformers==4.57.3", "accelerate==1.12.0",
        "ftfy", "sentencepiece", "imageio-ffmpeg", "protobuf"], check=True)
    payload = env / "request.json"
    payload.write_text(json.dumps(request), "utf-8")
    subprocess.run([python, __file__, "--render", str(payload)], check=True, env=os.environ.copy())


if __name__ == "__main__":
    try:
        if "--render" in sys.argv:
            render(json.loads(Path(sys.argv[-1]).read_text("utf-8")))
        else:
            bootstrap(JARVIS_REQUEST)  # Injected by the private local queue.
    except Exception as exc:
        event("failed", error=type(exc).__name__)
        raise
