/* Hex-Rays helper types and macros for the generated 3.19 code (codol_319_pmweapon_gen.c), 32-bit x86 only.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#ifndef CODOL_319_IDADEFS_H
#define CODOL_319_IDADEFS_H
#include <stdint.h>
#include <string.h>
#include <stdlib.h>
#include <math.h>
#include <stdbool.h>

typedef uint8_t _BYTE;
typedef uint16_t _WORD;
typedef uint32_t _DWORD;
typedef uint64_t _QWORD;
typedef int _BOOL4;
typedef int BOOL;
typedef char _BOOL1;
typedef unsigned char _UNKNOWN;
typedef unsigned int DWORD;
typedef char CHAR;
/* MSVC's SSE register union as Hex-Rays prints it (element access only; no intrinsics are used) */
typedef union { float m128_f32[4]; uint64_t m128_u64[2]; int8_t m128_i8[16]; int16_t m128_i16[8]; int32_t m128_i32[4];
                int64_t m128_i64[2]; uint8_t m128_u8[16]; uint16_t m128_u16[8]; uint32_t m128_u32[4]; } __m128;

#define LOBYTE(x)  (*((_BYTE *)&(x)))
#define LOWORD(x)  (*((_WORD *)&(x)))
#define LODWORD(x) (*((_DWORD *)&(x)))
#define HIBYTE(x)  (*((_BYTE *)&(x) + sizeof(x) - 1))
#define HIWORD(x)  (*((_WORD *)&(x) + sizeof(x) / 2 - 1))
#define HIDWORD(x) (*((_DWORD *)&(x) + 1))
#define BYTEn(x, n) (*((_BYTE *)&(x) + (n)))
#define BYTE1(x) BYTEn(x, 1)
#define BYTE2(x) BYTEn(x, 2)
#define BYTE3(x) BYTEn(x, 3)
#define SLOBYTE(x) (*((int8_t *)&(x)))
#define SLOWORD(x) (*((int16_t *)&(x)))
#define SLODWORD(x) (*((int32_t *)&(x)))
#define SHIWORD(x) (*((int16_t *)&(x) + 1))
static inline float ida_coerce_float(uint32_t v) { float f; memcpy(&f, &v, 4); return f; }
static inline double ida_coerce_double(uint64_t v) { double d; memcpy(&d, &v, 8); return d; }
#define COERCE_FLOAT(v) ida_coerce_float((uint32_t)(v))
#define COERCE_DOUBLE(v) ida_coerce_double((uint64_t)(v))
static inline uint16_t ida_rol2(uint16_t v, int n) { n &= 15; return (uint16_t)((v << n) | (v >> ((16 - n) & 15))); }
static inline uint32_t ida_rol4(uint32_t v, int n) { n &= 31; return (v << n) | (v >> ((32 - n) & 31)); }
#define __ROL2__(v, n) ida_rol2((uint16_t)(v), (n))
#define __ROR2__(v, n) ida_rol2((uint16_t)(v), 16 - (n))
#define __ROL4__(v, n) ida_rol4((uint32_t)(v), (n))
#define __ROR4__(v, n) ida_rol4((uint32_t)(v), 32 - (n))
#define __SPAIR64__(hi, lo) (((uint64_t)(uint32_t)(hi) << 32) | (uint32_t)(lo))
#define __PAIR64__(hi, lo) __SPAIR64__(hi, lo)
#define _BitScanReverse(index, mask) ((mask) ? (*(index) = 31 - __builtin_clz(mask), 1) : 0)
#define __readfsdword(x) 0
#define abs32(x) abs(x)
#define nullptr ((void *)0)
#ifndef NAN
#define NAN (__builtin_nanf(""))
#endif
#define __OFSUB__(x, y) (((x) < 0) != ((y) < 0) && ((x) < 0) != (((x) - (y)) < 0))
#define __OFADD__(x, y) (((x) < 0) == ((y) < 0) && ((x) < 0) != (((x) + (y)) < 0))
#define __CFADD__(x, y) ((uint32_t)(x) > (uint32_t)~(uint32_t)(y))
#define __CFSUB__(x, y) ((uint32_t)(x) < (uint32_t)(y))

/* client globals: arrays when the code subscripts them, else 32-bit cells holding a value or an address */
#define IDA_GLOBAL_ARRAY(type, name) type name[]
#define IDA_GLOBAL_CELL(type, name) type name
#define IDA_EXTERN_FN(name) int name()
/* code addresses Hex-Rays prints as constants (compared, never called) */
#define r319_loc_7FFFFF (*(char *)0x7FFFFF)
#define r319_loc_800100 (*(char *)0x800100)
#define r319_loc_81000F (*(char *)0x81000F)
#define r319_unk_1000000 (*(unsigned char *)0x1000000)
#define r319_unk_2004000 (*(unsigned char *)0x2004000)
#define r319_unk_4000000 (*(unsigned char *)0x4000000)
#define r319_unk_2000000 (*(unsigned char *)0x2000000)   /* 0x421DE0: &unk_2000000 = the button bit 0x2000000 */
#define r319_unk_7FFFFFC (*(unsigned char *)0x7FFFFFC)
#define r319_unk_8000000 (*(unsigned char *)0x8000000)
/* the client's pmove handler table (off_E5FCD0: two pointers per pm->handler), read as *(&off_E5FCD0 + 2 * i) */
extern void *r319_handler_table[16];
#define r319_off_E5FCD0 (r319_handler_table[0])
#endif
