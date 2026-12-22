"""Decode the source and each Swift-planned range separately. No Apple SDK required."""
from pathlib import Path
from subprocess import check_call, check_output
from tempfile import TemporaryDirectory
from hashlib import sha256
import json

ROOT = Path(__file__).resolve().parents[1]
CASES = [
    ("Silent30", [30], (320, 180), 0, False),
    ("Rotated60", [30, 30], (320, 180), 90, True),
    ("Fixture", [30, 30, 5], (160, 288), 0, True),
    ("UHD", [0.5], (3840, 2160), 0, False),
]


def decode(path, seek=()):
    return ["ffmpeg", "-v", "error", "-xerror", "-nostdin", *seek, "-i", path]


def frames(path, seek=()):
    report = check_output(decode(path, seek) + [
        "-map", "0:v:0", "-fps_mode", "passthrough", "-f", "framemd5", "-"
    ], text=True)
    return [line.rsplit(",", 1)[-1].strip() for line in report.splitlines()
            if line and not line.startswith("#")]


def verify(tool, name, durations, size, rotation, sound):
    path = ROOT / "Tests" / (name + ".mp4")
    before = sha256(path.read_bytes()).digest()
    streams = json.loads(check_output([
        "ffprobe", "-v", "error", "-show_streams", "-of", "json", path
    ]))["streams"]
    video, = [s for s in streams if s["codec_type"] == "video"]
    assert video["codec_name"] == "h264" and video["avg_frame_rate"] == "12/1"
    assert (video["width"], video["height"]) == size
    assert next((s["rotation"] for s in video.get("side_data_list", []) if "rotation" in s), 0) == rotation
    assert any(s["codec_type"] == "audio" for s in streams) == sound
    num, scale = map(int, video["time_base"].split("/"))
    ticks = video["duration_ts"] * num
    assert ticks == sum(durations) * scale
    plan = check_output([tool, str(ticks), str(scale)], text=True).splitlines()
    assert len(plan) == len(durations)
    original = frames(path)
    parts = []
    for index, row in enumerate(plan):
        start, length, filename = row.split()
        assert filename == f"Tesham-HD-{index + 1:03}.mp4"
        assert int(start) == sum(durations[:index]) * scale
        assert int(length) == durations[index] * scale
        seek = ["-ss", str(int(start) / scale), "-t", str(int(length) / scale)]
        part = frames(path, seek)
        assert len(part) == durations[index] * 12
        parts.extend(part)
        if sound:
            pcm = check_output(decode(path, seek) + ["-map", "0:a:0", "-ar", "16000",
                                                   "-ac", "1", "-f", "s16le", "-"])
            assert abs(len(pcm) / 32000 - durations[index]) < 0.05 and any(pcm)
    assert parts == original, "Missing, duplicated or reordered video frames"
    assert sha256(path.read_bytes()).digest() == before
    print(f"{name}: {durations} s, {len(parts)} frames in order, rotation {rotation}, audio {sound}")


if __name__ == "__main__":
    if not __debug__:
        raise RuntimeError("Run without -O so assertions are enabled.")
    with TemporaryDirectory() as work:
        binary = Path(work) / "read-plan"
        check_call(["swiftc", ROOT / "App/Core/ClipPlan.swift", ROOT / "ci/ReadPlan.swift", "-o", binary])
        for case in CASES:
            verify(binary, *case)
