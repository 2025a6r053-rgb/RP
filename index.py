import os
import sys

# Ensure the project root is in Python's import path
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from backend.main import app