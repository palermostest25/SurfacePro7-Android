#!/usr/bin/env python3
"""Rebuild every partition from a full payload.bin and compare it with the
images it was made from. Complements AOSP's paycheck.py (which checks the
structure and both signatures but no longer applies payloads).

  verify_payload.py payload.bin name=image [name=image ...]
"""
import bz2
import hashlib
import lzma
import os
import struct
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))


def main():
    out = tempfile.mkdtemp()
    subprocess.check_call(["protoc", "-I", HERE, "--python_out", out,
                           os.path.join(HERE, "update_metadata.proto")])
    sys.path.insert(0, out)
    import update_metadata_pb2 as um

    payload = sys.argv[1]
    images = dict(a.split("=", 1) for a in sys.argv[2:])
    with open(payload, "rb") as f:
        hdr = f.read(24)
        assert hdr[:4] == b"CrAU", "bad magic"
        ver, msize, ssize = struct.unpack(">QQI", hdr[4:])
        assert ver == 2
        m = um.DeltaArchiveManifest()
        m.ParseFromString(f.read(msize))
        data_start = 24 + msize + ssize
        bad = 0
        for pu in m.partitions:
            img = images.get(pu.partition_name)
            if not img:
                print("skip %s (no image given)" % pu.partition_name)
                continue
            h = hashlib.sha256()
            with open(img, "rb") as src:
                for op in pu.operations:
                    f.seek(data_start + op.data_offset)
                    blob = f.read(op.data_length)
                    assert hashlib.sha256(blob).digest() == op.data_sha256_hash, "blob hash"
                    if op.type == 0:
                        data = blob
                    elif op.type == 8:
                        data = lzma.decompress(blob)
                    elif op.type == 1:
                        data = bz2.decompress(blob)
                    else:
                        raise SystemExit("unexpected op type %d" % op.type)
                    for e in op.dst_extents:
                        n = e.num_blocks * m.block_size
                        chunk, data = data[:n], data[n:]
                        src.seek(e.start_block * m.block_size)
                        want = src.read(n)
                        want += b"\0" * (n - len(want))
                        if chunk != want:
                            bad += 1
                            print("MISMATCH %s block %d" % (pu.partition_name, e.start_block))
                        h.update(chunk)
            ok = h.digest() == pu.new_partition_info.hash
            print("%-18s %s (%d ops)" % (pu.partition_name, "ok" if ok else "HASH MISMATCH",
                                         len(pu.operations)))
            bad += 0 if ok else 1
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
