#!/usr/bin/env python

import re
from collections import Counter
from dataclasses import asdict, astuple, dataclass, field, fields
from enum import Enum
from itertools import groupby
from typing import List

from dictionaryconverter import (
    unidic2ud_map,
    chasenid2pos,
    chasenid2pos_en,
    ipadic2unidic,
)
