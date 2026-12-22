/*
 * A struct jp10 learn must refuse, because one field points to a struct
 * only declared here, after another field brought in a struct that is fine.
 * The refused one was left at the top of the output, with (null) for that
 * field's type, and the good one was taken away (found with SDL_Surface).
 */
struct closed;

struct size {
    long wide;
    long high;
};

struct picture {
    struct size *size;
    struct closed *map;
    long count;
};

long picture_count(struct picture *p)
{
    return p->count;
}

long size_wide(struct size *s)
{
    return s->wide;
}
