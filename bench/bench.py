#!/usr/bin/env python3
"""bench.py —— 上下文基准：从语料拼一段目标长度的 prompt，测 prefill / decode。

用法：
    python3 bench/bench.py --target 30000 --seed 7          # ~34.5k token
    python3 bench/bench.py --target 405000 --seed 9         # ~493k token
    python3 bench/bench.py --target 30000 --seed 7 --json   # 机器可读

数据从引擎日志解析（`/opt/logs/radiance.log` 的 `done from ... ttft=... tok/s` 行），
和默认配置一致。改过日志路径用 --log 指定。

⚠️ 同一个 prompt 连跑第二遍会命中前缀缓存（日志里 `cache N`、ttft 掉到 1 s 左右）。
   要测冷启动：换 --seed，或每发之间重启服务（./run.sh --stop-graceful && ./run.sh -d）。
"""
import argparse
import glob
import json
import os
import random
import re
import sys
import time
import urllib.request

DEFAULT_LOG = "/opt/logs/radiance.log"
DEFAULT_CORPUS = "/opt/radiance29"


def build_prompt(target_tokens: int, seed: int, corpus: str) -> str:
    parts = []
    for p in (glob.glob(os.path.join(corpus, "**/*.md"), recursive=True)[:20] +
              glob.glob(os.path.join(corpus, "core/**/*.cpp"), recursive=True)[:20]):
        try:
            parts.append(open(p, errors="ignore").read())
        except OSError:
            pass
    if not parts:
        sys.exit(f"bench: 语料目录里没找到 .md/.cpp：{corpus}")
    text = "\n".join(parts)
    sents = [s.strip() for s in re.split(r"(?<=[.!?])\s+", text) if 40 < len(s.strip()) < 400]
    random.seed(seed)
    random.shuffle(sents)
    need = target_tokens * 45 // 10          # 与 README 的数据同一生成规则
    out, n = [], 0
    while n < need:
        s = sents[n % len(sents)]
        out.append(s)
        n += len(s) + 1
    return " ".join(out)


def last_done_line(log_path: str) -> str:
    line = ""
    try:
        with open(log_path, errors="ignore") as f:
            for l in f:
                if "done from" in l:
                    line = l.rstrip("\n")
    except OSError as e:
        sys.exit(f"bench: 读不到日志 {log_path}: {e}")
    return line


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--target", type=int, default=30000, help="目标 token 数（近似）")
    ap.add_argument("--seed", type=int, default=7)
    ap.add_argument("--max-tokens", type=int, default=256,
                    help="生成长度；低于 128 会把预热算进 decode")
    ap.add_argument("--url", default="http://127.0.0.1:8000")
    ap.add_argument("--model", default=None)
    ap.add_argument("--log", default=DEFAULT_LOG)
    ap.add_argument("--corpus", default=DEFAULT_CORPUS)
    ap.add_argument("--json", action="store_true")
    args = ap.parse_args()

    if args.max_tokens < 128:
        print("警告：--max-tokens < 128 时 decode 会被预热拉低，长上下文尤其明显", file=sys.stderr)

    model = args.model
    if model is None:
        with urllib.request.urlopen(f"{args.url}/v1/models", timeout=10) as r:
            model = json.load(r)["data"][0]["id"]

    prompt = build_prompt(args.target, args.seed, args.corpus)
    body = json.dumps({"model": model, "prompt": prompt,
                       "max_tokens": args.max_tokens, "temperature": 0}).encode()
    req = urllib.request.Request(f"{args.url}/v1/completions", data=body,
                                 headers={"Content-Type": "application/json"})
    t0 = time.time()
    with urllib.request.urlopen(req, timeout=3600) as r:
        resp = json.load(r)
    wall = time.time() - t0

    line = last_done_line(args.log)
    m = dict(prompt=re.search(r"prompt=(\d+)", line),
             ttft=re.search(r"ttft=([\d.]+)s", line),
             tps=re.search(r"([\d.]+) tok/s", line),
             cache=re.search(r"cache (\d+)", line))
    result = {"model": model,
              "prompt_tokens": int(m["prompt"].group(1)) if m["prompt"] else resp.get("usage", {}).get("prompt_tokens"),
              "gen_tokens": args.max_tokens,
              "cached_tokens": int(m["cache"].group(1)) if m["cache"] else None,
              "ttft_s": float(m["ttft"].group(1)) if m["ttft"] else None,
              "decode_tps": float(m["tps"].group(1)) if m["tps"] else None,
              "wall_s": round(wall, 2)}
    if result["ttft_s"]:
        result["prefill_tps"] = round(result["prompt_tokens"] / result["ttft_s"])
    if result.get("cached_tokens"):
        print(f"注意：本次命中前缀缓存 {result['cached_tokens']} token，测的不是冷启动", file=sys.stderr)

    if args.json:
        print(json.dumps(result, ensure_ascii=False))
    else:
        print(f"prompt={result['prompt_tokens']}  gen={result['gen_tokens']}  "
              f"ttft={result['ttft_s']}s  prefill={result.get('prefill_tps')} tok/s  "
              f"decode={result['decode_tps']} tok/s  wall={result['wall_s']}s")


if __name__ == "__main__":
    main()
