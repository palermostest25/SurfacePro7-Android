#!/usr/bin/env python3
"""Edit an Android ext4 system image in place, without mounting it.

Everything goes through e2fsprogs' debugfs, so this needs no root, no loop
devices and no FUSE, and it runs the same on a laptop, in a container and on
GitHub Actions. New files get an owner, a mode and an SELinux label
(security.selinux xattr): given explicitly, or copied from the file being
replaced, or inherited from the parent directory.

Usage:
  imgedit.py IMAGE apply OPSFILE      apply an ops file (format below)
  imgedit.py IMAGE get PATH OUTFILE   copy one file out of the image
  imgedit.py IMAGE exists PATH        exit 0 if PATH exists
  imgedit.py IMAGE ls PATH            list a directory (names only)
  imgedit.py IMAGE free               print free bytes
  imgedit.py IMAGE grow-to-fit BYTES  grow the filesystem so BYTES more fit

Ops file: one operation per line, shell-style quoting, '#' comments.
  rm      PATH                          recursive; missing paths are fine
  mkdir   PATH [MODE UID GID CTX]       like mkdir -p
  put     HOSTFILE PATH [MODE UID GID CTX]
  tree    HOSTDIR PATH [UID GID CTX]    copy a directory tree (exec bit kept)
  symlink PATH TARGET
  ctx     PATH CTX                      set the SELinux label of one path
  chmod   PATH MODE
Any of MODE/UID/GID/CTX may be '-' to mean "inherit".
CTX is the short form (system_file) or the full u:object_r:system_file:s0.
"""
import os
import re
import shlex
import stat
import subprocess
import sys
import tempfile

S_IFREG = 0o100000
S_IFDIR = 0o040000


def die(msg):
    sys.stderr.write("imgedit: error: %s\n" % msg)
    sys.exit(1)


def full_ctx(ctx):
    if ctx in (None, "-", ""):
        return None
    return ctx if ctx.startswith("u:") else "u:object_r:%s:s0" % ctx


class Image:
    def __init__(self, path):
        self.path = path
        self._attr_cache = {}
        self._exists_cache = {}

    # --------------------------------------------------------- read side ---
    def debugfs(self, request, write=False):
        cmd = ["debugfs"] + (["-w"] if write else []) + ["-R", request, self.path]
        p = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        return p.stdout.decode("utf-8", "replace"), p.stderr.decode("utf-8", "replace")

    def exists(self, path):
        if path in self._exists_cache:
            return self._exists_cache[path]
        out, err = self.debugfs('stat "%s"' % path)
        ok = "Inode:" in out
        self._exists_cache[path] = ok
        return ok

    def attrs(self, path):
        """(mode, uid, gid, ctx) of an existing path."""
        if path in self._attr_cache:
            return self._attr_cache[path]
        out, _ = self.debugfs('stat "%s"' % path)
        m = re.search(r"Type:\s*(\w+)\s+Mode:\s*(\d+)", out)
        u = re.search(r"User:\s*(\d+)\s+Group:\s*(\d+)", out)
        if not m or not u:
            die("cannot stat %s in image" % path)
        ftype = m.group(1)
        mode = int(m.group(2), 8)
        ctx = None
        xout, _ = self.debugfs('ea_get "%s" security.selinux' % path)
        xm = re.search(r"(u:[A-Za-z0-9_:.\-]+)", xout)
        if xm:
            ctx = xm.group(1)
        res = (ftype, mode, int(u.group(1)), int(u.group(2)), ctx)
        self._attr_cache[path] = res
        return res

    def listdir(self, path):
        """[(name, is_dir)] for a directory, without . and .."""
        out, _ = self.debugfs('ls -p "%s"' % path)
        res = []
        for line in out.splitlines():
            # /ino/mode/uid/gid/name/size/
            parts = line.split("/")
            if len(parts) < 7:
                continue
            name = "/".join(parts[5:-2])
            if name in (".", "..") or not name:
                continue
            mode = int(parts[2], 8)
            res.append((name, stat.S_ISDIR(mode)))
        return res

    def free_bytes(self):
        out, _ = self.debugfs("stats")
        fb = int(re.search(r"Free blocks:\s*(\d+)", out).group(1))
        bs = int(re.search(r"Block size:\s*(\d+)", out).group(1))
        return fb * bs

    def block_info(self):
        out, _ = self.debugfs("stats")
        bc = int(re.search(r"Block count:\s*(\d+)", out).group(1))
        bs = int(re.search(r"Block size:\s*(\d+)", out).group(1))
        return bc, bs

    def get(self, path, outfile):
        out, err = self.debugfs('dump "%s" "%s"' % (path, outfile))
        if not os.path.exists(outfile):
            die("could not read %s from image: %s" % (path, err.strip()))

    def grow_to_fit(self, extra):
        free = self.free_bytes()
        margin = 128 * 1024 * 1024
        if free >= extra + margin:
            return
        bc, bs = self.block_info()
        new_blocks = bc + (extra + margin - free + bs - 1) // bs
        new_blocks = (new_blocks + 255) // 256 * 256
        subprocess.run(["e2fsck", "-fy", self.path], stdout=subprocess.DEVNULL)
        r = subprocess.run(["resize2fs", self.path, str(new_blocks)],
                           stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        if r.returncode != 0:
            die("resize2fs failed:\n" + r.stdout.decode())
        print("imgedit: grew filesystem from %d to %d blocks" % (bc, new_blocks))

    # -------------------------------------------------------- write side ---
    def run_script(self, lines):
        with tempfile.NamedTemporaryFile("w", delete=False, suffix=".debugfs") as f:
            f.write("\n".join(lines) + "\n")
            script = f.name
        p = subprocess.run(["debugfs", "-w", "-f", script, self.path],
                           stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        os.unlink(script)
        err = p.stderr.decode("utf-8", "replace")
        # debugfs echoes every command on stderr prefixed with "debugfs: ";
        # anything else is a real complaint.
        bad = [l for l in err.splitlines()
               if l.strip() and not l.startswith("debugfs ")
               and not l.startswith("debugfs:")]
        if p.returncode != 0 or bad:
            die("debugfs reported problems:\n  " + "\n  ".join(bad[:40]))
        self._attr_cache.clear()
        self._exists_cache.clear()


def q(s):
    if '"' in s:
        die("double quote in path not supported: %r" % s)
    return '"%s"' % s


class Planner:
    """Turns ops into one debugfs script."""

    def __init__(self, img):
        self.img = img
        self.lines = []
        self.created = {}       # path -> ("d"|"f", mode, uid, gid, ctx)
        self.removed = set()
        self.tmpfiles = []
        self.added_bytes = 0

    # attribute helpers ----------------------------------------------------
    def _known(self, path):
        if path in self.created:
            return True
        if any(path == r or path.startswith(r + "/") for r in self.removed):
            return False
        return self.img.exists(path)

    def _attrs(self, path):
        if path in self.created:
            return self.created[path]
        ftype, mode, uid, gid, ctx = self.img.attrs(path)
        return ("d" if ftype == "directory" else "f", mode, uid, gid, ctx)

    def _ctx_line(self, path, ctx):
        if not ctx:
            return
        tf = tempfile.NamedTemporaryFile("wb", delete=False)
        tf.write(ctx.encode() + b"\0")
        tf.close()
        self.tmpfiles.append(tf.name)
        self.lines.append("ea_set -f %s %s security.selinux" % (q(tf.name), q(path)))

    def _set_attrs(self, path, is_dir, mode, uid, gid, ctx):
        mode_full = (S_IFDIR if is_dir else S_IFREG) | (mode & 0o7777)
        self.lines.append("set_inode_field %s mode 0%o" % (q(path), mode_full))
        self.lines.append("set_inode_field %s uid %d" % (q(path), uid))
        self.lines.append("set_inode_field %s gid %d" % (q(path), gid))
        self._ctx_line(path, ctx)

    @staticmethod
    def _opt(v, default, conv=lambda x: x):
        return default if v in (None, "-") else conv(v)

    # ops ------------------------------------------------------------------
    def rm(self, path):
        path = path.rstrip("/")
        if not self._known(path) or path in ("", "/"):
            return
        if path in self.created:
            die("rm of a path created in the same ops file: %s" % path)
        self._rm_walk(path, self._attrs(path)[0] == "d")
        self.removed.add(path)

    def _rm_walk(self, path, is_dir):
        if is_dir:
            for name, sub_is_dir in self.img.listdir(path):
                self._rm_walk(path + "/" + name, sub_is_dir)
            self.lines.append("rmdir %s" % q(path))
        else:
            self.lines.append("rm %s" % q(path))

    def mkdir(self, path, mode=None, uid=None, gid=None, ctx=None):
        path = path.rstrip("/")
        if self._known(path):
            if any(v not in (None, "-") for v in (mode, uid, gid, ctx)):
                t, m0, u0, g0, c0 = self._attrs(path)
                self._set_attrs(path, True, self._opt(mode, m0, lambda x: int(x, 8)),
                                self._opt(uid, u0, int), self._opt(gid, g0, int),
                                full_ctx(ctx) or c0)
            return
        parent = os.path.dirname(path)
        self.mkdir(parent)
        _, pm, pu, pg, pc = self._attrs(parent)
        m = self._opt(mode, 0o755, lambda x: int(x, 8))
        u = self._opt(uid, 0, int)
        g = self._opt(gid, 0, int)
        c = full_ctx(ctx) or pc
        self.lines.append("mkdir %s" % q(path))
        self._set_attrs(path, True, m, u, g, c)
        self.created[path] = ("d", m, u, g, c)

    def put(self, host, path, mode=None, uid=None, gid=None, ctx=None):
        if not os.path.isfile(host):
            die("no such host file: %s" % host)
        parent, name = os.path.dirname(path), os.path.basename(path)
        self.mkdir(parent)
        if self._known(path):
            _, m0, u0, g0, c0 = self._attrs(path)
            self.rm(path)
            self.removed.discard(path)
        else:
            _, _, _, _, pc = self._attrs(parent)
            exe = os.access(host, os.X_OK)
            m0, u0, g0, c0 = (0o755 if exe else 0o644), 0, 0, pc
        m = self._opt(mode, m0, lambda x: int(x, 8))
        u = self._opt(uid, u0, int)
        g = self._opt(gid, g0, int)
        c = full_ctx(ctx) or c0
        self.lines.append("cd %s" % q(parent or "/"))
        self.lines.append("write %s %s" % (q(os.path.abspath(host)), q(name)))
        self.lines.append("cd /")
        self._set_attrs(path, False, m, u, g, c)
        self.created[path] = ("f", m, u, g, c)
        self.added_bytes += os.path.getsize(host)

    def tree(self, hostdir, path, uid=None, gid=None, ctx=None):
        if not os.path.isdir(hostdir):
            die("no such host dir: %s" % hostdir)
        self.mkdir(path, None, uid, gid, ctx)
        for root, dirs, files in os.walk(hostdir):
            dirs.sort()
            rel = os.path.relpath(root, hostdir)
            dst = path if rel == "." else path + "/" + rel
            for d in dirs:
                self.mkdir(dst + "/" + d, "0755", uid, gid, ctx)
            for f in sorted(files):
                hp = os.path.join(root, f)
                if os.path.islink(hp):
                    self.symlink(dst + "/" + f, os.readlink(hp))
                    continue
                mode = "0755" if os.access(hp, os.X_OK) else "0644"
                self.put(hp, dst + "/" + f, mode, uid, gid, ctx)

    def symlink(self, path, target):
        parent, name = os.path.dirname(path), os.path.basename(path)
        self.mkdir(parent)
        if self._known(path):
            self.rm(path)
            self.removed.discard(path)
        self.lines.append("cd %s" % q(parent or "/"))
        self.lines.append("symlink %s %s" % (q(name), q(target)))
        self.lines.append("cd /")
        _, _, _, _, pc = self._attrs(parent)
        self._ctx_line(path, pc)
        self.created[path] = ("f", 0o777, 0, 0, pc)

    def ctx(self, path, ctx):
        self._ctx_line(path, full_ctx(ctx))

    def chmod(self, path, mode):
        t, m0, u0, g0, c0 = self._attrs(path)
        self._set_attrs(path, t == "d", int(mode, 8), u0, g0, c0)

    def cleanup(self):
        for t in self.tmpfiles:
            try:
                os.unlink(t)
            except OSError:
                pass


def apply_ops(img, opsfile):
    base = os.path.dirname(os.path.abspath(opsfile))
    plan = Planner(img)
    with open(opsfile) as f:
        for lineno, raw in enumerate(f, 1):
            line = raw.strip()
            if not line or line.startswith("#"):
                continue
            args = shlex.split(line)
            op, rest = args[0], args[1:]

            def host(p):
                return p if os.path.isabs(p) else os.path.join(base, p)
            try:
                if op == "rm":
                    plan.rm(*rest)
                elif op == "mkdir":
                    plan.mkdir(*rest)
                elif op == "put":
                    plan.put(host(rest[0]), *rest[1:])
                elif op == "tree":
                    plan.tree(host(rest[0]), *rest[1:])
                elif op == "symlink":
                    plan.symlink(*rest)
                elif op == "ctx":
                    plan.ctx(*rest)
                elif op == "chmod":
                    plan.chmod(*rest)
                else:
                    die("%s:%d: unknown op %r" % (opsfile, lineno, op))
            except TypeError as e:
                die("%s:%d: bad arguments for %s: %s" % (opsfile, lineno, op, e))
    if not plan.lines:
        print("imgedit: %s: nothing to do" % opsfile)
        return
    # Make room first (removals are applied in the same pass, so this is
    # conservative).
    img.grow_to_fit(plan.added_bytes + 4096 * len(plan.created))
    img.run_script(plan.lines)
    plan.cleanup()
    print("imgedit: %s: %d commands, %.1f MiB added" %
          (os.path.basename(opsfile), len(plan.lines), plan.added_bytes / 1048576.0))


def main():
    if len(sys.argv) < 3:
        print(__doc__)
        sys.exit(2)
    img = Image(sys.argv[1])
    cmd = sys.argv[2]
    if not os.path.isfile(img.path):
        die("no such image: %s" % img.path)
    if cmd == "apply":
        apply_ops(img, sys.argv[3])
    elif cmd == "get":
        img.get(sys.argv[3], sys.argv[4])
    elif cmd == "exists":
        sys.exit(0 if img.exists(sys.argv[3]) else 1)
    elif cmd == "ls":
        for name, is_dir in img.listdir(sys.argv[3]):
            print(name + ("/" if is_dir else ""))
    elif cmd == "free":
        print(img.free_bytes())
    elif cmd == "grow-to-fit":
        img.grow_to_fit(int(sys.argv[3]))
    else:
        die("unknown command %s" % cmd)


if __name__ == "__main__":
    main()
