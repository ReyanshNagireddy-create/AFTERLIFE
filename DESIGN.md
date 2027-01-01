# Design

## The idea

A lake between mountains, under whatever sky it is outside. The light follows the phone's clock, with no location. Each thing you finish becomes one star, and rest shines as brightly as anything else. Stars never stand for health, worth or a score.

**One live sky per screen.** Today, a session, the welcome pages and the skies preview each draw the landscape live. Everywhere else it's a still picture inside a card, so charts and words stay calm.

## The sky

Six lights: dawn, morning, afternoon, golden hour, twilight and midnight. The app blends between them by the minute, and a change takes 1.2 seconds. The mountains, water, clouds, stars and grain are all calculated, so there are no image files and no loop to notice.

- **How hard it works:** 30 pictures a second while you're touching it and 24 otherwise. 15 with less detail in Low Power Mode or when the phone is warm. A still picture when the phone is hot. Nothing at all when hidden or in the background.
- **Reduce Motion:** a still picture, no drift or tilt.
- **Words on the sky:** the picture darkens behind them, more by day than by night. Tests measure the real pixels at all six lights and fail below 4.5 to 1: Today, the welcome, a session and its questions.
- **Preview:** Debug builds have **Settings → Developer → Skies**, with all six and a slider through the day.

## Tokens

All in `Afterlife/Design/Palette.swift`. Night is the design's home. Light mode is a full appearance of its own, and most colors have an increased-contrast version too.

| Token | Light | Dark | Use |
| --- | --- | --- | --- |
| canvas | `#F2F5FF` | `#070B14` | Page |
| surface | `#FFFFFF` | `#101827` | Cards |
| control | `#E3E8F5` | `#1D2840` | Chips and quiet buttons |
| ink, primary | `#101827` | `#F2F5FF` | Words, main button |
| secondary | `#4C5975` | `#9CAAC2` | Supporting words |
| action | `#0A6A5E` | `#83E8D6` | Links and selection |
| aurora | `#0B7F70` | `#83E8D6` | Plans |
| solar | `#B85714` | `#FFAB78` | Time past a plan |
| lavender | `#6B57C8` | `#AA98FF` | School |
| danger | `#B3261E` | `#FF9A8F` | Buttons that delete or erase |

### Kinds of star

| Kind | Light | Dark | Shape |
| --- | --- | --- | --- |
| Learning | `#1C7FD0` | `#3E9BEA` | Diamond |
| Creativity | `#C45F16` | `#DE7A33` | Four points |
| Personal growth | `#0C8A66` | `#27AB80` | Triangle |
| Rest | `#7440C4` | `#9268DE` | Crescent |
| Relationships | `#C93F80` | `#E2689F` | Circle |
| Milestone | `#8F6A00` | `#F2CE6B` | Five points |

A kind always has its shape or name beside it, so color is never the only clue. Stacked charts always use one order: learning, creativity, growth, rest, relationships.

- **Type:** San Francisco, with fixed-width digits for times. Big light numerals are kept for the time you have and the time that's left.
- **Space:** 20-point margins, 8-point rhythm, corners of 18 and 26 points, 44-point targets.
- **Glass:** iOS 26's own glass on floating controls, frosted material before that, and solid with Reduce Transparency.

| Motion | Time |
| --- | --- |
| Press | 120 ms |
| Choosing | 220 ms |
| A card opening | 350 ms |
| One screen becoming another | 400 ms |
| The light changing | 1.2 s |
| Finishing something | 1.5 s |

Animations can be interrupted, and nothing waits for one: a session is saved before its star appears. Haptics mark choosing a time, starting, finishing, saving and picking a star. None play while scrolling.

## Screens

| Tab | Built around | Leads to |
| --- | --- | --- |
| Today | How long you have, one suggestion, and "Opening an app?" | Session, reflection, plans, this week's stars |
| Insights | One observation, then the week's chart | Weekly Replay, Butterfly Effect, Algorithm Mirror, schoolwork, phone time |
| Future | A path across the lake that you can drag along | The math, saved plans, skill path, firsts |
| Experiments | A question, and two routines woven over days | Setup, today's routine, history, result |
| Memories | The constellation | Timeline, photos, recaps, capsules, challenges |

Settings opens from the top right of every tab.

## Showing what's known

The same marks are used in the replay, the numbers and the exports.

| Mark | Means |
| --- | --- |
| Thin outline | Planned |
| Solid line | Recorded, exact to the second |
| Amber | Past the plan |
| Hatching and ≈ | Estimated, from signals or your own guess |
| Diamond | Turned in |
| Fading end | It started, and nobody knows when it ended |

- Seconds appear only where a time was recorded to the second.
- Planned minutes never count as time spent. An unanswered plan is "Outcome unknown".
- A day with nothing recorded is unknown, not zero, unless you say the record is complete.
- Phone time, plans and Screen Time are never added into one total.

## How reminders learn

Only from your answer to "Was that reminder helpful?". Finishing early, silence and shorter phone use teach it nothing.

- Each kind of reminder starts even, as if you'd already said two yes and two no. Answers halve in weight every 28 days.
- It looks at similar situations first and leans on everything else until there are enough of them.
- Unless you turn on **Try different reminders**, you always get exactly the one you picked.
- **Try different reminders** uses one of the other kinds you allow on 1 plan in 10. "Too often" stops it at once.
- A sentence about what it learned needs at least five answers. The page also shows the range the true share is probably in, the answers behind it, and what would change its mind.
- You can correct an answer, forget a pattern, pause, or start over. Forgetting sticks after a restart.
- The two-week comparison is separate: a random schedule fixed at the start, with the same rules as any experiment here.

## How the Butterfly Effect compares

One question, set in advance: on days with at least ten minutes of other phone time in the half hour before you planned to start, did you start later than on similar days with almost none?

- Only days you marked as complete count, one observation a day.
- School days are matched with school days, and only with work of about the same size.
- Nothing is summed up until there are six matched pairs across three weeks. Then it shows the middle value for each side, every pair, the days left out, and what else could explain it.
- **Show me the opposite** lists the pairs that went the other way.
- No causal words, no arrows, no procrastination score.

## How suggestions are ranked

Plain arithmetic on the phone. The same history and choices always give the same order.

`score = 45% preference + 25% goal + 15% energy + 10% time + 5% novelty`, minus a fixed 0.08 if it was the last thing shown.

- **Preference** starts neutral, as if you'd already said two yes and two no. Each answer then counts, and halves in weight every 28 days. 65% comes from that activity, 35% from similar ones at that time of day. "Unsure" and missing answers don't count.
- **Goal** follows the priority you gave. An idea is credited to a goal only when it's linked to it or clearly fits its words.
- **Never shown:** hidden ideas, ideas that need more time than you have, and ideas for another place. "Too hard" rests an idea for two weeks; "Wrong time" rests it for that part of the day.
- **What it says:** real counts and dates, and only after at least five ratings. Until then it names your time and your goal.
- **Turning it off** removes your answers, novelty and repetition from the ranking. *Forget* sets a cutoff date that survives restarts.

A test plays 35 simulated days with a hidden preference. The learned ranking picked something worthwhile 95% of the time, against 10% for the fixed one. That shows the arithmetic works on made-up data; it says nothing about real people.

## How experiments stay fair

- Days are paired by weekday and split by a stored random seed, so both routines get similar days. The schedule is fixed at the start.
- The app asks for your planned start time before it shows which routine today is.
- Doing the routine and getting the result are asked separately. Skipping a routine is recorded, not judged.
- A missing day is shown as missing, never as a failure.
- A result needs at least five recorded days for each routine and 70% of planned days. Otherwise it says "Too little information to compare."
- Results show both counts, the difference, the missing days and what the test can't tell you. Before-and-after comparisons are labelled as observation only.
- Changing the question or the measure starts a new version, so old answers aren't mixed in.

## Words

Short, direct, no blame. "Rest was the plan. Logged." No streaks, scores, rankings, red backlogs or claims about what your time was worth.
