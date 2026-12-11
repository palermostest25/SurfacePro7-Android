#!/usr/bin/env python3
"""Build a signed, full A/B OTA payload (payload.bin) for BlissOS.

BlissOS installs are A/B: the installer creates kernel_a/_b, initrd_a/_b,
recovery_a/_b and system_a/_b image files, and update_engine writes an update
into the inactive slot. Official BlissOS OTAs carry four partitions:
initrd, kernel, ramdisk-recovery and system. This writes the same thing, laid
out like delta_generator does for a full payload (major version 2, minor 0,
2 MiB operations, the smallest of REPLACE / REPLACE_BZ / REPLACE_XZ):

  CrAU | version | manifest size | metadata-signature size
  manifest (DeltaArchiveManifest) | metadata signature
  operation data ... | payload signature

and the payload_properties.txt that update_engine wants as headers.

Usage:
  make_ota.py --key ota.pem --out payload.bin --timestamp N [--spl YYYY-MM-DD]
              --part initrd=initrd.img --part kernel=kernel
              --part ramdisk-recovery=ramdisk-recovery.img
              --part system=system.img[:ext4:postinstall]

Needs: python3-protobuf, python3-cryptography. The protobuf module is
generated on the fly from scripts/ota/update_metadata.proto (AOSP).
"""
import argparse
import base64
import bz2
import hashlib
import lzma
import os
import struct
import subprocess
import sys
import tempfile
from concurrent.futures import ProcessPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
BLOCK = 4096
CHUNK_BLOCKS = 512           # 2 MiB per operation, like delta_generator
MAGIC = b"CrAU"
MAJOR = 2


def load_proto():
    out = tempfile.mkdtemp(prefix="ota-proto-")
    proto_dir = os.path.join(HERE, "ota")
    subprocess.check_call(["protoc", "-I", proto_dir, "--python_out", out,
                           os.path.join(proto_dir, "update_metadata.proto")])
    sys.path.insert(0, out)
    import update_metadata_pb2 as um  # noqa: E402
    return um


def compress_chunk(args):
    path, offset, length = args
    with open(path, "rb") as f:
        f.seek(offset)
        data = f.read(length)
    if len(data) < length:                      # pad the last block
        data += b"\0" * (length - len(data))
    cands = [(0, data)]                          # REPLACE
    xz = lzma.compress(data, format=lzma.FORMAT_XZ, check=lzma.CHECK_CRC32,
                       preset=6)
    cands.append((8, xz))                        # REPLACE_XZ
    if len(xz) > len(data) // 8:                 # bz2 only when xz didn't crush it
        cands.append((1, bz2.compress(data, 9)))  # REPLACE_BZ
    t, blob = min(cands, key=lambda c: len(c[1]))
    return t, blob, hashlib.sha256(blob).digest()


def file_hash(path, size):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        left = size
        while left:
            b = f.read(min(left, 1 << 20))
            if not b:
                h.update(b"\0" * left)          # padding
                break
            h.update(b)
            left -= len(b)
    return h.digest()


def sign(key, digest):
    from cryptography.hazmat.primitives import hashes
    from cryptography.hazmat.primitives.asymmetric import padding, utils
    return key.sign(digest, padding.PKCS1v15(), utils.Prehashed(hashes.SHA256()))


def signatures_blob(um, sig):
    s = um.Signatures()
    e = s.signatures.add()
    e.data = sig
    e.unpadded_signature_size = len(sig)
    return s.SerializeToString()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--key", required=True, help="RSA private key (PEM)")
    ap.add_argument("--out", required=True)
    ap.add_argument("--timestamp", type=int, required=True)
    ap.add_argument("--spl", default="")
    ap.add_argument("--part", action="append", required=True,
                    help="name=path[:fstype:postinstall]")
    ap.add_argument("--jobs", type=int, default=os.cpu_count() or 2)
    a = ap.parse_args()

    um = load_proto()
    from cryptography.hazmat.primitives import serialization
    key = serialization.load_pem_private_key(open(a.key, "rb").read(), None)
    sig_len = key.key_size // 8

    manifest = um.DeltaArchiveManifest()
    manifest.block_size = BLOCK
    manifest.minor_version = 0
    manifest.max_timestamp = a.timestamp
    if a.spl:
        manifest.security_patch_level = a.spl

    blobs_path = a.out + ".blobs"
    data_off = 0
    with open(blobs_path, "wb") as blobs, ProcessPoolExecutor(a.jobs) as pool:
        for spec in a.part:
            name, rest = spec.split("=", 1)
            bits = rest.split(":")
            path = bits[0]
            size = os.path.getsize(path)
            padded = (size + BLOCK - 1) // BLOCK * BLOCK
            pu = manifest.partitions.add()
            pu.partition_name = name
            if len(bits) > 1 and bits[1]:
                pu.filesystem_type = bits[1]
            if len(bits) > 2 and bits[2] == "postinstall":
                pu.run_postinstall = True
            if name == "system":
                pu.version = str(a.timestamp)
            pu.new_partition_info.size = padded
            pu.new_partition_info.hash = file_hash(path, padded)

            chunks = []
            for start in range(0, padded // BLOCK, CHUNK_BLOCKS):
                n = min(CHUNK_BLOCKS, padded // BLOCK - start)
                chunks.append((start, n))
            work = [(path, s * BLOCK, n * BLOCK) for s, n in chunks]
            sys.stderr.write("make_ota: %-18s %8.1f MiB, %d ops\n" %
                             (name, size / 1048576.0, len(chunks)))
            for (start, n), (t, blob, h) in zip(chunks, pool.map(compress_chunk, work, chunksize=4)):
                op = pu.operations.add()
                op.type = t
                op.data_offset = data_off
                op.data_length = len(blob)
                op.data_sha256_hash = h
                ext = op.dst_extents.add()
                ext.start_block = start
                ext.num_blocks = n
                blobs.write(blob)
                data_off += len(blob)

    # The payload signature goes right after the data; its size must be in
    # the manifest before anything is hashed.
    sig_blob_len = len(signatures_blob(um, b"\0" * sig_len))
    manifest.signatures_offset = data_off
    manifest.signatures_size = sig_blob_len
    mbytes = manifest.SerializeToString()
    meta_sig_len = sig_blob_len
    header = MAGIC + struct.pack(">QQI", MAJOR, len(mbytes), meta_sig_len)
    metadata = header + mbytes
    meta_hash = hashlib.sha256(metadata).digest()
    meta_sig = signatures_blob(um, sign(key, meta_hash))
    assert len(meta_sig) == meta_sig_len

    # The payload hash covers the metadata and the data, but not the
    # metadata signature (update_engine and AOSP's paycheck both skip it).
    ph = hashlib.sha256()
    ph.update(metadata)
    with open(blobs_path, "rb") as blobs:
        for b in iter(lambda: blobs.read(1 << 20), b""):
            ph.update(b)
    payload_sig = signatures_blob(um, sign(key, ph.digest()))
    assert len(payload_sig) == sig_blob_len

    fh = hashlib.sha256()
    with open(a.out, "wb") as out, open(blobs_path, "rb") as blobs:
        for part in (metadata, meta_sig):
            out.write(part)
            fh.update(part)
        for b in iter(lambda: blobs.read(1 << 20), b""):
            out.write(b)
            fh.update(b)
        out.write(payload_sig)
        fh.update(payload_sig)
    os.unlink(blobs_path)

    size = os.path.getsize(a.out)
    props = ("FILE_HASH=%s\nFILE_SIZE=%d\nMETADATA_HASH=%s\nMETADATA_SIZE=%d\n" %
             (base64.b64encode(fh.digest()).decode(), size,
              base64.b64encode(meta_hash).decode(), len(metadata)))
    with open(os.path.join(os.path.dirname(os.path.abspath(a.out)),
                           "payload_properties.txt"), "w") as f:
        f.write(props)
    sys.stderr.write("make_ota: wrote %s (%.1f MiB)\n%s" % (a.out, size / 1048576.0, props))


if __name__ == "__main__":
    main()
