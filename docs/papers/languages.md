# How many mistakes does an agent make in JP10, and in four other languages?

A report of December 30, 2026. The runs were made that day, with JP10 2.0.1. The comparison is paused.

**This tests agents that write new code from an exact spec. It doesn't test people, and it doesn't test changes to existing code.**

## The answers

1. **The teaching pages probably help on the larger task.** By the rule set beforehand the result is just met, and it hangs on one run.
2. **JP10 is viable, at a time comparable to assembly.** With Opus every run was accepted, and every one of the 15 comparison runs' programs passed the hidden test. JP10 took about 1.3 times as long as GAS and NASM, and over twice as long as C and Python.
3. **Failed tests were rare in every language. Refused builds came almost only from JP10, by design.** On these tasks the checker added cost. No result here shows that it added safety.

## How it was done

Each run is a fresh session of an agent in a sealed folder: Claude Code 2.1.358 with Claude Opus 5.6, and JP10 2.0.1. It gets a spec and an acceptance test, and is done when the test says ACCEPTED. A hidden test then tries the first accepted program on 600 random sessions the agent never saw.

- **Two tasks:** `card`, which simulates checks from a card game, of 200 to 650 lines, and `sheet`, a small spreadsheet, of 640 to 1,800.
- **The same for all five languages:** the spec, the tests, the tools, and only the language's own standard library.
- **JP10 sessions read its docs first,** as nobody learned JP10 anywhere else. That cost up to $0.45 more a run and isn't in the times or costs below.
- **A mistake** is a refused build or a failed acceptance test, up to the first ACCEPTED. A recorder outside the session's reach counted them.

## The five languages on `sheet`, with Opus

Three runs each. The mistakes are given run by run, the rest as medians.

| | C | Python | GAS | NASM | JP10 |
| --- | ---: | ---: | ---: | ---: | ---: |
| Refused builds | 0, 0, 0 | 0, 0, 0 | 0, 0, 0 | 0, 2, 0 | 8, 7, 7 |
| Failed tests | 0, 0, 0 | 0, 0, 0 | 0, 2, 0 | 0, 0, 0 | 0, 0, 0 |
| Hidden test passed | 3 of 3 | 3 of 3 | 3 of 3 | 3 of 3 | 3 of 3 |
| Minutes to acceptance | 2.0 | 2.6 | 4.2 | 4.2 | 5.5 |
| Lines | 721 | 659 | 1,438 | 1,433 | 1,720 |
| Cost of the task | $0.63 | $0.86 | $1.18 | $1.14 | $1.79 |

**On `card`,** one run each: no failed test in any language, 4 refused builds in JP10 and none elsewhere. Minutes: C 0.6, Python 0.6, GAS 1.3, NASM 1.6, JP10 1.9.

**JP10's refusals were cheap:** about 6 seconds each from the message to the repair. Most were an entry missing from a function's lists, or a value lost in a call.

**The failed tests in GAS were one mistake and one accident:**

- **The mistake is one of logic.** `copy` took the `M` of `SUM(` for the name of a cell, which gave a wrong answer in one place and a crash in another. **The same mistake builds in JP10 2.0.1,** as it is no fault of a register or a contract.
- **The accident:** the session replaced its own source by an empty file, and tested that. It is counted like any other failed test.

**NASM's two refused builds are one mistake,** an address it can't encode, tried twice.

## Do the teaching pages help?

JP10 has two pages written for agents, [ai-start.md](../ai-start.md) and [ai-lessons.md](../ai-lessons.md). On each task five Opus sessions had them beside the [reference](../reference.md) and the [cheat sheet](../cheatsheet.md), and five had not.

**The rule was set before the runs:** compare every session with the pages to every one without, 25 pairs. At least 23 have to be better with the pages.

| `sheet` | Pairs better with the pages | Rule |
| --- | ---: | --- |
| Counting every refusal | 23 of 25 | just met |
| Counting the odd run by the 7 refusals it showed | 22 of 25 | just missed |

The odd run let a script add what the checker asked for, build after build, and so had 669 refusals. It showed 7 of them.

**A second look, not part of the rule: the medians,** which the odd run hardly moves. 5 mistakes with the pages, and 9 to 10 without, depending on whether the odd run counts as 669 or as 7, and whether failed tests are counted too.

**A page for someone who knows GAS** was tried in place of the two, in five more `sheet` runs. The median was 8 mistakes. Against the teaching pages it did worse in 23 of 25 pairs, and against no page no difference showed. It was dropped.

**On `card` no difference showed:** 3 refusals in the middle with the pages, and 2 without. The task was too small to tell.

## A weaker model: one round with Haiku, marked

**One thing went wrong, and it was in the set-up.** A spending limit was given to Claude Code in a way that shows the session what it has left. The Opus runs had no such limit, so more than the model changed. **The JP10 run doesn't count:** the session gave up because of the limit, before it wrote the program.

| `sheet`, Haiku 5.5, one run each | C | Python | GAS | NASM | JP10 |
| --- | ---: | ---: | ---: | ---: | --- |
| Refused builds | 0 | 0 | 2 | 0 | doesn't count |
| Failed tests | 1 | 1 | 1 | 1 | doesn't count |
| Hidden test passed | **no** | **no** | yes | yes | doesn't count |
| Minutes to acceptance | 5.4 | 4.0 | 17.5 | 10.7 | |

- **More mistakes than Opus in every language that finished.** Two accepted programs were wrong in the hidden test: C in 26 of 600 sessions, and Python when its output can't be written. What C got wrong was not traced.
- **The failed tests were all of logic or a misread spec,** such as an empty line answered with "bad line". None was a fault of a register or a contract.
- **The prediction, written beforehand,** was that GAS and NASM fail tests that JP10 turns into refused builds. They did fail tests, but so did C and Python, and without a JP10 program the rest can't be answered.

## What wasn't answered

- **Weaker coders:** whether a weaker model can learn JP10 from its docs, and whether the checker helps it more. The Haiku round can't say, and no other model was tried.
- **Changes to existing code.** A lost register is likelier where one changes a function without knowing all its callers. The checker is made for that, and nothing here tested it.
- **Leverage tasks:** what JP10 has and the others don't, such as a program locked to the system calls it lists. That is the next comparison, once the filter generator exists.
- **People.** Nothing here says how a person fares.

## How far to trust it

- **Three runs a language are few.** They show that mistakes are rare on such tasks, and not which of GAS, NASM, C or Python has fewest. A failure in one run of three can be chance.
- **The tasks suit the others:** short, new, and with an exact spec.
- **The network:** from the second round of `sheet` on, only the model's own address could be reached, and nothing else was tried. In the 35 runs before that it was open, with the network tools hidden. Their commands and files were searched, and showed no network use.
- **Everything is kept:** every transcript, program and test result. They are not in this repository.
