/* totalphys-cap = N (MB): the physical memory a program is told of, at most N. It only lowers a report.
 * Used by virtual_ios.c; tested by tests/swift (MadeiraNtdllTests). */
#ifndef IOS_TOTALPHYS_CAP_H
#define IOS_TOTALPHYS_CAP_H

/* The pages to report instead of `pages`; cap_mb: 0 or less for no cap. */
static inline unsigned long long ios_totalphys_cap( unsigned long long pages, long long cap_mb, unsigned long long page_size )
{
    unsigned long long cap_pages = cap_mb > 0 ? ((unsigned long long)cap_mb << 20) / page_size : 0;

    return cap_pages && pages > cap_pages ? cap_pages : pages;
}

#endif
