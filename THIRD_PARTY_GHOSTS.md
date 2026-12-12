# Third-party ghosts in this repository

`Ghost_Widget_Project/TestGhosts/` holds three ghosts made by other people. The tests and Debug builds use them, and
release builds of the app leave them out. Each is included unmodified, under its own terms, which are quoted from the
readme inside its package. The full text is in each `.nar`. They are **not** covered by this project's licence.

| Package | Ghost | Authors | Terms |
|---|---|---|---|
| `test_emily4.nar` | Emily/Phase4.5 | Emily/Phase4.5 Project | [CC BY-NC 4.0](https://creativecommons.org/licenses/by-nc/4.0/): share with credit, not commercially |
| `test_simplicity_template.nar` | Simplicity template | Zichqec | "Free to use to create whatever ghost you like, no need to credit me" |
| `test_konnoyayame.nar` | 紺野ややめ (はろーYAYAわーるど template) | umeici, ukiya, ponapalt and contributors | Unlicense (public domain). Its shell (`shell/master/`) is by SATO M under [CC BY-NC-ND 2.1 JP](https://creativecommons.org/licenses/by-nc-nd/2.1/jp/): share unmodified, with credit, not commercially |

The engine tests also run many other well-known ghosts. Their licences don't allow redistribution, or they don't
state one, so they aren't included. Tests that need them are skipped when they're missing.
