#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Root convenience wrapper: see ``scripts/download_models.py --help``."""

import os
import runpy
import sys

if __name__ == "__main__":
    target = os.path.join(os.path.dirname(os.path.abspath(__file__)), "scripts", "download_models.py")
    sys.argv[0] = target
    runpy.run_path(target, run_name="__main__")