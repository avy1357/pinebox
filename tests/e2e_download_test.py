# -*- coding: utf-8 -*-
"""PineBox 端到端本地测试：解析 -> 下载 -> MP4 结构验证。

镜像 DouyinParser.swift 的完整链路，真实下载一条抖音视频，
并用自写的 MP4 box 解析器验证文件结构完整、可正常播放。
"""
import json
import re
import struct
import sys
import urllib.request

UA = ("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) "
      "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1")

SHORT_LINK = "https://v.douyin.com/L4FJNR3/"
OUT_PATH = "downloaded_test.mp4"

results = []


def check(name, ok, detail=""):
    results.append((name, ok))
    print(f"[{'PASS' if ok else 'FAIL'}] {name}" + (f"  ({detail})" if detail else ""))


def fetch(url, headers=None, timeout=30):
    req = urllib.request.Request(url, headers={"User-Agent": UA, **(headers or {})})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return resp.geturl(), resp.read()


# ---------- 1. 解析链路 ----------
final_url, _ = fetch(SHORT_LINK)
m = re.search(r"(?:video|note)/(\d+)", final_url)
check("short link 302 -> aweme_id", bool(m), m.group(1) if m else "no match")
aweme_id = m.group(1)

share_url = f"https://www.iesdouyin.com/share/video/{aweme_id}/"
_, html_bytes = fetch(share_url)
html = html_bytes.decode("utf-8", errors="replace")

m = re.search(r"window\._ROUTER_DATA\s*=\s*(\{.*?\})\s*</script>", html, re.S)
payload = m.group(1) if m else None
check("share page contains _ROUTER_DATA", bool(payload))

data = json.loads(payload)
loader = data["loaderData"]
# 结构驱动：找第一个含 videoInfoRes 的页面（loaderData 里 video_layout 等干扰 key 不能按前缀匹配）
page = next((v for v in loader.values()
             if isinstance(v, dict) and isinstance(v.get("videoInfoRes"), dict)), None)
check("videoInfoRes located", page is not None)
item = page["videoInfoRes"]["item_list"][0]

title = item.get("desc", "")
author = (item.get("author") or {}).get("nickname", "")
play_addr = item["video"]["play_addr"]
uri = play_addr.get("uri", "")
url_list = play_addr.get("url_list", [])

play_url = None
for u in url_list:
    if "/play" in u:
        play_url = u.replace("playwm", "play")
if not play_url and uri:
    play_url = f"https://aweme.snssdk.com/aweme/v1/play/?video_id={uri}&ratio=720p&line=0"
check("watermark-free play URL built", bool(play_url), play_url[:80] if play_url else "-")
check("title parsed", bool(title), title[:40])
check("author parsed", bool(author), author)

# ---------- 2. 完整下载 ----------
req = urllib.request.Request(play_url, headers={"User-Agent": UA})
with urllib.request.urlopen(req, timeout=120) as resp:
    video = resp.read()
check("downloaded complete file", len(video) > 100_000, f"{len(video)/1_048_576:.1f} MB")

with open(OUT_PATH, "wb") as f:
    f.write(video)

# ---------- 3. MP4 box 结构验证（自写解析器） ----------
def walk_boxes(buf, start=0, end=None, depth=0, path=""):
    """遍历 MP4 box 树，返回 [(path, box_start, box_size)]。

    containers: 容器 box -> 子 box 的额外偏移（stsd 在 version/flags+entry_count
    之后才开始排列子 box，需要跳过 8 字节）。
    """
    end = len(buf) if end is None else end
    boxes = []
    pos = start
    containers = {"moov": 0, "trak": 0, "mdia": 0, "minf": 0, "stbl": 0,
                  "edts": 0, "udta": 0, "moof": 0, "traf": 0, "mvex": 0,
                  "stsd": 8}
    while pos + 8 <= end:
        size = struct.unpack(">I", buf[pos:pos+4])[0]
        btype = buf[pos+4:pos+8]
        try:
            btype = btype.decode("ascii")
        except UnicodeDecodeError:
            break
        if size == 1:
            size = struct.unpack(">Q", buf[pos+8:pos+16])[0]
            header = 16
        elif size == 0:
            size = end - pos
            header = 8
        else:
            header = 8
        if size < header or pos + size > end:
            break
        full = f"{path}/{btype}" if path else btype
        boxes.append((full, pos, size))
        if btype in containers and depth < 8:
            extra = containers[btype]
            boxes.extend(walk_boxes(buf, pos + header + extra, pos + size, depth + 1, full))
        pos += size
    return boxes


boxes = walk_boxes(video)
types = {b[0].split("/")[-1] for b in boxes}

check("MP4 has ftyp box", "ftyp" in types)
check("MP4 has moov box (index/headers)", "moov" in types)
check("MP4 has mdat box (media data)", "mdat" in types)

# mvhd 提取时长
duration_s = None
for path, pos, size in boxes:
    if path.split("/")[-1] == "mvhd":
        version = video[pos + 8]
        if version == 0:
            timescale = struct.unpack(">I", video[pos+20:pos+24])[0]
            dur = struct.unpack(">I", video[pos+24:pos+28])[0]
        else:
            timescale = struct.unpack(">I", video[pos+28:pos+32])[0]
            dur = struct.unpack(">Q", video[pos+32:pos+40])[0]
        if timescale:
            duration_s = dur / timescale
        break
check("mvhd duration extracted", duration_s is not None and duration_s > 0,
      f"{duration_s:.1f}s" if duration_s else "-")

# 编码轨道存在性
codecs = {"avc1": "H.264", "avc3": "H.264", "hvc1": "H.265", "hev1": "H.265",
          "av01": "AV1", "mp4a": "AAC audio", "opus": "Opus audio"}
found = [label for cc, label in codecs.items() if cc in types]
check("codec tracks found", len(found) >= 1, ", ".join(found) if found else "-")

# 尝试 avc1 提取分辨率
res = None
for path, pos, size in boxes:
    if path.split("/")[-1] == "avc1" and size >= 40:
        w = struct.unpack(">H", video[pos+32:pos+34])[0]
        h = struct.unpack(">H", video[pos+34:pos+36])[0]
        if w and h:
            res = f"{w}x{h}"
        break
print(f"       resolution = {res}" if res else "       resolution = n/a")

# ---------- 汇总 ----------
print("\n=== E2E SUMMARY ===")
print(f"  aweme_id : {aweme_id}")
print(f"  title    : {title}")
print(f"  author   : {author}")
print(f"  file     : {OUT_PATH}  {len(video)/1_048_576:.1f} MB")
print(f"  duration : {duration_s:.1f} s" if duration_s else "  duration : n/a")
print(f"  codecs   : {', '.join(found) or '-'}")
fails = sum(1 for _, ok in results if not ok)
print(f"  RESULT   : {len(results) - fails}/{len(results)} checks passed")
sys.exit(0 if fails == 0 else 1)
