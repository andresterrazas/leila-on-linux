#!/usr/bin/env python3
"""Fingerprint of the shader translator's source (the Linux side of translator-key.ps1).

The preload runs again only when this changes. Same files as the PowerShell script:
crates/victory-shader (sources and Cargo.toml), victory-gpu's shader_cache.rs, Cargo.lock and
rust-toolchain.toml, each as its relative path and a newline followed by its bytes.
"""
import hashlib
import pathlib
import sys


def key(root: pathlib.Path) -> str:
    files = sorted((root / "crates/victory-shader/src").rglob("*.rs"))
    files += [
        root / "crates/victory-shader/Cargo.toml",
        root / "crates/victory-gpu/src/shader_cache.rs",
        root / "Cargo.lock",
        root / "rust-toolchain.toml",
    ]
    entries = sorted((f.relative_to(root).as_posix(), f) for f in files)
    sha = hashlib.sha256()
    for rel, path in entries:
        sha.update((rel + "\n").encode())
        sha.update(path.read_bytes())
    return sha.hexdigest()


if __name__ == "__main__":
    print(key(pathlib.Path(sys.argv[1]).resolve()))
