/* Compile with -Wl,--wrap=sinh,--wrap=cosh on glibc 2.44 x86-64 so
 * Lua's math functions also link against earlier glibc versions. */
extern double compat_sinh(double);
extern double compat_cosh(double);
__asm__(".symver compat_sinh,sinh@GLIBC_2.2.5");
__asm__(".symver compat_cosh,cosh@GLIBC_2.2.5");
double __wrap_sinh(double x) { return compat_sinh(x); }
double __wrap_cosh(double x) { return compat_cosh(x); }
