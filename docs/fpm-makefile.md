# NAME

**fpm-make** - generate a portable GNU Makefile from an fpm project

# SYNOPSIS

    fpm make [OPTIONS]
    fpm-make [OPTIONS]

# DESCRIPTION

**fpm-***make* *is a Fortran Package Manager (***fpm***) plugin that
parses an fpm.toml* manifest, resolves Fortran/C/C++ module
dependencies, and exports a standalone, portable GNU Makefile.

Exporting a Makefile allows projects to be built in environments where
**fpm** *is* not installed (once dependencies are fetched), or to take
advantage of standard Make capabilities such as parallel builds (*make*
**-j***), keep-going builds across* multiple targets (*make* **-k***),
custom install paths, and integration with system* packaging workflows.

# OPTIONS

****--profile** \<name\>**

:   Select the **fpm** *build profile ('debug' or*

<!-- -->

****--build-dir** \<dir\>**

:   Specify the root build output directory. Defaults to

<!-- -->

****--compiler** \<cmd\>**

:   Specify the Fortran compiler command (e.g., gfortran, ifx,
    nvfortran). Defaults to \$FPM_FC, then \$FC, then 'gfortran'.

****--c-compiler** \<cmd\>**

:   Specify the C compiler command. Defaults to \$FPM_CC or \$CC.

****--cxx-compiler** \<cmd\>**

:   Specify the C++ compiler command. Defaults to \$FPM_CXX or \$CXX.

****--archiver** \<cmd\>**

:   Specify the static library archiver command. Defaults to \$FPM_AR or
    \$AR.

****--flag** \<flags\>**

:   Extra Fortran compiler flags to include in the generated rules. May
    be specified multiple times.

****--c-flag** \<flags\>**

:   Extra C compiler flags to include in the generated rules. May be
    specified multiple times.

****--cxx-flag** \<flags\>**

:   Extra C++ compiler flags to include in the generated rules. May be
    specified multiple times.

****--link-flag** \<flags\>**

:   Extra linker flags to include in the generated rules. May be
    specified multiple times.

****-o***,* **--output** \<file\>**

:   Write the generated Makefile to \<file\>. Defaults to

<!-- -->

****--prefix** \<dir\>**

:   Set the default installation prefix (PREFIX) in the generated
    Makefile. Defaults to '\$(HOME)/.local'.

****-h***,* **--help****

:   Display usage information and exit.

****-u***,* **--usage****

:   Display a summary table of command-line options and defaults, then
    exit.

****-v***,* **--version****

:   Display version information and exit.

# GENERATED MAKEFILE TARGETS

**all**

:   Build all libraries and non-test executables (default target).

**deps**

:   Verify that external dependency directories exist under DEPS_DIR,
    and attempt to fetch missing dependencies using

**run**

:   Build the project and run non-test **executable***(s). Use*
    TARGET=\<name\> to select a specific executable and ARGS="..." to
    pass runtime arguments.

**test**

:   Build and run the project's test suite. Use TESTS="..." to filter
    specific test executables and TEST_ARGS="..." to pass arguments to
    tests.

**install**

:   Install executables to BINDIR, libraries to LIBDIR, and module
    (.mod) files to INCDIR.

**uninstall**

:   Remove installed executables, libraries, and .mod files from PREFIX.

**clean**

:   Safely remove build artifacts in BUILD_DIR.

**distclean**

:   Run clean and remove fetched dependencies in DEPS_DIR.

**help**

:   Display a summary of available targets and configurable variables.

# GENERATED MAKEFILE VARIABLES

FC, CC, CXX, AR

        Compiler and archiver commands (overridable via environment or make CLI).

EXTRA_FFLAGS, EXTRA_CFLAGS, EXTRA_CXXFLAGS, EXTRA_LDFLAGS

        Additional compile or link flags appended at Make invocation time.

## BUILD_DIR

Root build output directory (default: build/\<compiler\>).

## DEPS_DIR

External dependency directory (default: build/dependencies).

## PREFIX

Base installation directory (default: \$(HOME)/.local).

BINDIR, LIBDIR, INCDIR

        Installation directories for binaries ($(PREFIX)/bin), libraries
        ($(PREFIX)/lib), and Fortran .mod files ($(PREFIX)/include).

> TARGET, ARGS
>
>         Target executable name and runtime arguments for 'make run'.
>
> TESTS, TEST_ARGS
>
>         Space-separated test filter list and runtime arguments for 'make
>         test'.

# CONTRIBUTORS

-   Developed with coding and debugging assistance from Gemini (Google).

<!-- -->

       Portions of this plugin were generated with assistance from Gemini (Google).

# EXAMPLES

Generate a default debug Makefile and build in parallel:

        fpm make
        make -j$(nproc)

Generate a release Makefile using Intel's ifx compiler:

        fpm make --profile release --compiler ifx -o Makefile.ifx
        make -f Makefile.ifx

Keep building remaining programs even if some compiler-specific demos
fail:

        make -k

Build and run a specific executable with arguments:

        make run TARGET=myprog ARGS="--verbose input.dat"

Install binaries, libraries, and .mod files to a custom prefix:

        make install PREFIX=/usr/local

# SEE ALSO

**fpm***(1),* **make***(1),* **gfortran***(1)*
