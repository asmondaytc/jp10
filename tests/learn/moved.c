/* moved.c: gcc copies a value, the C changes what it was copied from, and the
 * copy is used after that, for jp10 learn's tests.  In 2.0 learn could read the
 * changed value in place of the copy, and said nothing. */
struct thing {
    int id;
    int count;
    double price;
};

/* the variable changed keeps its name, so jp10 check saw nothing */
unsigned shifted(unsigned number, unsigned by)
{
    unsigned square = number * number;
    unsigned old = number;
    number <<= 20;
    return (old / by) * number + square;
}

unsigned added(unsigned number, unsigned by)
{
    unsigned square = number * number;
    unsigned old = number;
    number += square;
    return (old % by) ^ number ^ square;
}

/* the variable changed has a new name: jp10 check saw this one (r269) */
unsigned renamed(unsigned number)
{
    unsigned square = number * number;
    unsigned large = square << 20;
    return (square - (number % square)) ^ square ^ large;
}

/* a copy that is not changed before its division is still left out */
long unchanged(long number, long by)
{
    long old = number;
    long quotient = old / by;
    number ^= 5;
    return quotient ^ number;
}

/* a copied index, scaled by gcc itself for an item of 16 bytes: refused */
double item_before(struct thing *things, long place)
{
    double price = things[place].price;
    place += 3;
    return price + (double)place;
}

/* the same, with the change and the use in different blocks: refused */
double item_later(struct thing *things, struct thing *others, long place, long by)
{
    long old = place;
    double price = things[old].price;
    place ^= by;
    if (by > 0)
        price += others[old].price;
    return price * (double)place;
}

/* and one that does not change */
double item_same(struct thing *things, long place)
{
    double price = things[place].price;
    return price + (double)place;
}

/* the copy as the argument of a call */
long half(long number, long by)
{
    return number / by;
}

long called(long number, long by)
{
    long old = number;
    number ^= by;
    return half(old, by) - number / 3;
}
