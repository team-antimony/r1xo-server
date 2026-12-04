/* SPDX-License-Identifier: AGPL-3.0-or-later */
/*
 * Centralized engine spec-violation tracker for CODOL_DEBUG_BUILD.
 * Compiles out completely in release builds (zero runtime overhead).
 */

#ifndef CODOL_DEBUG_SPEC_H
#define CODOL_DEBUG_SPEC_H

#ifdef __cplusplus
extern "C" {
#endif

typedef enum {
    SPEC_WIRE = 0,
    SPEC_PMOVE,
    SPEC_WEAPON,
    SPEC_SCRIPT,
    SPEC_MEM,
    SPEC_TICK,
    SPEC_THREAD,
    SPEC_CAT_COUNT
} codol_spec_cat_t;

#ifdef CODOL_DEBUG_BUILD

void CODOL_SpecInit(void);
void CODOL_SpecViolation(codol_spec_cat_t cat, const char *file, int line, const char *fmt, ...);
void CODOL_SpecReport(const char *reason);
void CODOL_SpecClear(void);
unsigned int CODOL_SpecTotalCount(void);
unsigned int CODOL_SpecUniqueCount(void);
const char *CODOL_SpecCategoryName(codol_spec_cat_t cat);

#define CODOL_SPEC_VIOLATION(cat, ...) \
    CODOL_SpecViolation((cat), __FILE__, __LINE__, __VA_ARGS__)

#define CODOL_SPEC_CHECK(cat, cond, ...) \
    do { \
        if (!(cond)) { \
            CODOL_SpecViolation((cat), __FILE__, __LINE__, __VA_ARGS__); \
        } \
    } while (0)

#else

#define CODOL_SpecInit()               ((void)0)
#define CODOL_SpecReport(reason)       ((void)0)
#define CODOL_SpecClear()              ((void)0)
#define CODOL_SpecTotalCount()         (0u)
#define CODOL_SpecUniqueCount()        (0u)
#define CODOL_SPEC_VIOLATION(cat, ...) ((void)0)
#define CODOL_SPEC_CHECK(cat, cond, ...) ((void)0)

#endif /* CODOL_DEBUG_BUILD */

#ifdef __cplusplus
}
#endif

#endif /* CODOL_DEBUG_SPEC_H */
