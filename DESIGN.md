# Design

## The idea

A sunrise made of contour lines. Every completed action this week adds one line, and rest counts the same as anything else. The sun and lines never stand for health, worth or a score.

## Tokens

All in `Afterlife/Design/Palette.swift`. Each color has light, dark and increased-contrast values.

| Token | Light | Dark | Use |
| --- | --- | --- | --- |
| canvas | `#F7F6F2` | `#0D141B` | Page |
| surface | `#FFFFFF` | `#18232E` | Cards |
| control | `#EEEDE6` | `#233240` | Chips and quiet buttons |
| ink | `#18232C` | `#F5F6F0` | Words |
| secondary | `#52616B` | `#AFBCC5` | Supporting words |
| action | `#116558` | `#7ED9BE` | Main button, selection |
| apricot | `#F79D65` | `#F7A873` | Illustration only |
| violet | `#7864AD` | `#9B88CF` | Illustration, routine A |
| dawn | `#FBE3D3` | `#3A2C25` | Sample data strip |
| danger | `#B3261E` | `#FF9A8F` | Buttons that delete or erase |

- **Type:** San Francisco, with rounded fixed-width digits for times.
- **Space:** 20-point margins, 8-point rhythm, corners of 16 and 22 points, 44-point targets.
- **Motion:** 180 ms for taps, 320 ms for moves. One exception: a new horizon line draws itself over 0.9 s. With Reduce Motion on, it simply appears.
- **Contrast:** `ContrastTests` checks every word-and-background pairing in light, dark and increased contrast. The lowest is 5.2 to 1. Chart colors reach at least 3 to 1 and always come with a name or symbol.

## Screens

| Tab | Built around | Leads to |
| --- | --- | --- |
| Today | One suggestion and the horizon | Session, reflection, plan, quick log, why this suggestion |
| Insights | One observation, then precise charts | Day records, table view, custom dates, phone time, Screen Time (Connected) |
| Future | Moving a plan and seeing the hours change | The arithmetic, saved plans, comparison, skill path, firsts |
| Experiments | Two routines on a shared timeline | Setup, today's routine, history, result |
| Memories | Photos and words, like a journal | Editor, capsules, challenges, weekly recap, month and year |

Settings opens from the top right of every tab.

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
