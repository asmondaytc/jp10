/* 8. A linked list, walked to its end */
struct node {
    long value;
    struct node *next;
};

long list_length(const struct node *p)
{
    long n = 0;

    while (p != 0) {
        n++;
        p = p->next;
    }
    return n;
}

long list_sum(const struct node *p)
{
    long sum = 0;

    for (; p != 0; p = p->next)
        sum += p->value;
    return sum;
}

struct node *list_last(struct node *p)
{
    if (p == 0)
        return 0;
    while (p->next != 0)
        p = p->next;
    return p;
}
