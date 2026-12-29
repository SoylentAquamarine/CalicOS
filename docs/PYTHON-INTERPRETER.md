# Native Python interpreter roadmap

Goal: full Python 3 language compatibility, written in Calico C, running locally on CalicOS without a Linux backend or external runtime. Keep it an optional module.

## Reference
Pin a stable CPython release; import source, grammar, tests and licenses into a reference-only directory. Preserve PSF and applicable third-party notices. Select the exact version before implementation.

## Phases
1. Build object model, allocation, reference counting, cyclic garbage collection, Unicode and exceptions.
2. Implement tokenizer, indentation, parser, AST, scope analysis, compiler and interactive REPL.
3. Implement bytecode VM, frames, functions, closures, classes, descriptors, generators, exceptions, imports, context managers and async/await.
4. Implement core built-ins and containers, numeric semantics including arbitrary precision integers, strings, bytes, iteration and introspection.
5. Map filesystem, console, clocks, threading, synchronization, sockets, subprocesses and environment interfaces onto native CalicOS services. Document unsupported OS-specific behavior.
6. Port the standard library incrementally, prioritizing io, os, sys, pathlib, json, math, re, collections, datetime, networking, TLS and testing. Audit licenses and dependencies.
7. Add packaging, module discovery and pure-Python package installation. Native CPython extension ABI compatibility is a separate advanced milestone; do not promise existing binary wheels will run.
8. Run upstream language and library tests, differential tests against the pinned CPython release, fuzz parsers and validate resource limits. Test on supported hardware.

## Architecture
Separate Calico C modules for parser, compiler, VM, objects, memory, built-ins, OS adapters and libraries. Keep upstream reference code out of the native build. No remote execution dependency. Start with a working local REPL and script execution, then expand toward full compatibility.

## Acceptance
Publish a versioned compatibility matrix, test results and known gaps. Full compatibility requires passing the applicable upstream tests; platform-specific omissions must be explicit. This document is a plan, not an implemented interpreter.
