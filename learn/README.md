# The lessons for jp10 learn

Small C files, each with its JP10 beside it, in this order:

| Lesson | C | Shows |
| --- | --- | --- |
| 1 | `count.c` | count a letter in some text |
| 2 | `length.c` | the length of a text, and copying one |
| 3 | `largest.c` | the largest number in an array, and its average as a decimal |
| 4 | `reverse.c` | reverse an array in place |
| 5 | `pairs.c` | a loop inside a loop, leaving both at once |
| 6 | `months.c` | a switch |
| 7 | `items.c` | a struct with several fields, an array of them, and a pointer to one |
| 8 | `list.c` | a linked list walked to its end |
| 9 | `fib.c` | a function that calls itself |
| 10 | `divide.c` | division and remainder, by a variable and by 10 |
| 11 | `bits.c` | and, or, xor and shifts, such as counting the bits that are set |
| 12 | `primes.c` | one file with six functions that call each other |

Until `jp10 learn` exists (part 2), the `.j10` files are written by hand
from gcc 16.2's output with the options in PLAN.md, chapter 11, "jp10
learn".  Each is a library, as the C has no `main`, and passes `jp10
check`.
