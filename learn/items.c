/* 7. A struct with several fields, an array of them, and a pointer to one */
struct item {
    int id;
    int count;
    double price;
};

double stock_value(const struct item *items, long n)
{
    double total = 0.0;

    for (long i = 0; i < n; i++)
        total += items[i].count * items[i].price;
    return total;
}

struct item *cheapest(struct item *items, long n)
{
    struct item *best = 0;

    for (long i = 0; i < n; i++)
        if (best == 0 || items[i].price < best->price)
            best = &items[i];
    return best;
}

void restock(struct item *it, int more)
{
    it->count += more;
}
