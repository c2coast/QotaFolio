What: the list prices of the Claude models a plan can name, `prices.json`, made from `anthropic.yml`, the file pydantic keeps and checks against Anthropic's own page.
Where: https://github.com/pydantic/genai-prices/blob/18b6cbfbea4f43c79e40ace350df685a08380c0a/prices/providers/anthropic.yml
Commit: 18b6cbfbea4f43c79e40ace350df685a08380c0a (29 December 2026; Opus 5.6 and Sonnet 5.6 checked there on 21 December).
Licence: MIT, `LICENSE` beside this file.
For: the unit of `price.mjs`. `write` is a cache write that lives five minutes, as a helper's does, and `writeHour` one that lives an hour, as the main session's does. Haiku 5.5 charges `above` for the whole request once its prompt passes 100,000 tokens, five times as much.
