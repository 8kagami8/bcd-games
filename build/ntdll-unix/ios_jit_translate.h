/* Where a PE address lies in the JIT pool for a process. The file that includes this has the mapping table (ios_jit_mappings,
 * ios_jit_mapping_count). Used by virtual_ios.c; tested by tests/swift (MadeiraNtdllTests). */
#ifndef IOS_JIT_TRANSLATE_H
#define IOS_JIT_TRANSLATE_H

/* Translate a PE address to a JIT pool address for a specific process.
 * An entry owned by `owner_peb` wins; otherwise the NULL-owner (parent)
 * entry applies. Child processes only own copies of ntdll — every other
 * module resolves to the shared parent copy via the fallback. */
void *ios_jit_translate_addr_for_owner(void *addr, void *owner_peb)
{
    int i, fallback = -1, any_live = -1;
    uintptr_t a = (uintptr_t)addr;

    for (i = 0; i < ios_jit_mapping_count; i++)
    {
        uintptr_t base = (uintptr_t)ios_jit_mappings[i].pe_base;
        if (a >= base && a < base + ios_jit_mappings[i].size)
        {
            if (ios_jit_mappings[i].owner_peb == owner_peb)
                return (void *)((uintptr_t)ios_jit_mappings[i].jit_base + (a - base));
            if (!ios_jit_mappings[i].owner_peb && fallback < 0) fallback = i;
            if (any_live < 0) any_live = i;
        }
    }
    if (fallback >= 0)
        return (void *)((uintptr_t)ios_jit_mappings[fallback].jit_base
                        + (a - (uintptr_t)ios_jit_mappings[fallback].pe_base));
    /* ml454 (#74): PE image ranges are globally unique in the single shared
     * address space — an entry CONTAINING the address IS the right copy even
     * when the caller's owner_peb doesn't match (observed: the renderer
     * thread's owner resolution missed for webhelper's xtajit64 copy and a
     * live in-range entry was refused → 65k-fault pass-through storm at the
     * GuestToHostMap dtor → the #74 lock re-entry chain).  The cross-copy
     * disease this owner check guards against needs a SAME-VA ambiguity,
     * which cannot exist here. */
    if (any_live >= 0)
    {
        static int xany_n;
        if (xany_n < 20)
        {
            xany_n++;
            dprintf(2, "[xlate-any] addr=%p owner=%p matched live entry pe=%p owner=%p (exact-owner miss) rev=ml454\n",
                    addr, owner_peb, ios_jit_mappings[any_live].pe_base,
                    ios_jit_mappings[any_live].owner_peb);
        }
        return (void *)((uintptr_t)ios_jit_mappings[any_live].jit_base
                        + (a - (uintptr_t)ios_jit_mappings[any_live].pe_base));
    }
    return addr;  /* Not in any mapping */
}

#endif
