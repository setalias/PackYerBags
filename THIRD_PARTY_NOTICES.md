# Third-party notices

PackYerBags' own code is all rights reserved (see `LICENSE`). It contains or adapts the following.

## LibStub

- What: `Libs/LibStub/LibStub.lua`, the library version stub, unchanged.
- Source: https://www.wowace.com/projects/libstub
- License: public domain

## ForeverKit

- What: `Libs/ForeverKit/`, the shared kit for these addons, by the same author (all rights
  reserved, same as this addon).

## BagsNasty engine

- What: `Libs/BagsNastyEngine/`, the decision engine from BagsNasty, by the same author
  (all rights reserved, same as this addon), copied unchanged. Its quest rules are adapted
  from KW Quest Trash (Krool World Forever, below).

## Krool World Forever

- What: `tools/forever-api/` (the Forever API allowlist, its builder and the API lint script),
  used only during development and not shipped in the addon. The quest rules in
  `Libs/BagsNastyEngine/Engine.lua` and `QuestData.lua` are adapted from KW Quest Trash.
- Source: https://github.com/Krool/KroolWorldForever
- License: MIT

```
MIT License

Copyright (c) 2026 Krool

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

The allowlist itself is generated from Blizzard's API documentation in
https://github.com/Gethe/wow-ui-source (branch `forever`).

## Read at runtime, not bundled

**QuestieDB** (quest data for keep or dump decisions), **Auctionator** (auction prices),
**Pawn** (gear upgrades) and **BagsNasty** (Sell and Trash verdicts, Always keep) are optional. PackYerBags reads them through their public APIs when they
are installed and includes none of their code or data.
