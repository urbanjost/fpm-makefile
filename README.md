# fpm-makefile (`fpm makefile`)

An [fpm](https://fortran-lang.org) plugin that resolves your project's
dependency graph and generates a standalone, portable **GNU Makefile**.

## Why use `fpm-makefile`?

While `fpm` excels at day-to-day Fortran development, exporting a standard
`Makefile` unlocks workflows that `fpm` does not natively provide:

* **Keep-going builds (`make -k`):** Compile every independent module
and executable in a large repository even if one or two compiler-specific
demo programs fail.

* **Zero-`fpm` target builds:** Distribute a `Makefile` (alongside
fetched dependencies) so users or CI runners can build with just `make`
and a compiler.

* **Fine-grained installation:** Standard `install` and `uninstall`
targets separating executables (`BINDIR`), static/shared libraries
(`LIBDIR`), and `.mod` files (`INCDIR`).

* **Flag injection at build time:** Append compiler or linker flags
on the fly via `EXTRA_FFLAGS` and `EXTRA_LDFLAGS` without regenerating
build files.

---

## Installation

Clone the repository and install the `fpm-make` plugin binary into a
directory on your `PATH` (such as `~/.local/bin`):

```bash
git clone https://github.com/urbanjost/fpm-makefile
cd fpm-makefile
fpm install --prefix ~/.local
```

Once `fpm-makefile` is in your `PATH`, `fpm` automatically discovers it as
the `fpm makefile` subcommand.

---

## Quick Start

From the root of any `fpm` project:

```bash
# 1. Generate Makefile
fpm makefile

# 2. Build in parallel
make -j 5

# 3. Run the executable
make run

# 4. Run the test suite
make test
```

---

## CLI Options (`fpm makefile`)

| Option | Description | Default |
| :--- | :--- | :--- |
| `--profile <name>` | Build profile (`debug` or `release`) | `debug` |
| `--build-dir <dir>` | Root build output directory | `build` |
| `--compiler <cmd>` | Fortran compiler command (`gfortran`, `ifx`, etc.) | `$FPM_FC` / `$FC` / `gfortran` |
| `--c-compiler <cmd>` | C compiler command | `$FPM_CC` / `$CC` |
| `--cxx-compiler <cmd>` | C++ compiler command | `$FPM_CXX` / `$CXX` |
| `--archiver <cmd>` | Archiver command | `$FPM_AR` / `$AR` |
| `--flag <flags>` | Extra Fortran flags (repeatable) | *(none)* |
| `--c-flag <flags>` | Extra C flags (repeatable) | *(none)* |
| `--cxx-flag <flags>` | Extra C++ flags (repeatable) | *(none)* |
| `--link-flag <flags>` | Extra linker flags (repeatable) | *(none)* |
| `-o, --output <file>` | Output Makefile path | `Makefile` |
| `--prefix <dir>` | Default `PREFIX` in the generated Makefile | `$(HOME)/.local` |
| `-h, --help` | Show help message and exit | |
| `-u, --usage` | Show option summary table and exit | |
| `-v, --version` | Show version information and exit | |

---

## Generated Makefile Usage

Run `make help` in any directory with a generated `Makefile` to see
available targets and active variable defaults.

### Targets

* **`make` / `make all`**: Checks dependencies (`deps`), compiles
  all modules, builds archives/shared libraries, and links all non-test
  executables.
* **`make deps`**: Verifies external dependency directories under
 `DEPS_DIR` and runs `fpm update --fetch-only` if any are missing.
* **`make run`**: Builds and runs executable targets.
  * Multi-executable projects: `make run TARGET=app_name ARGS="--flag value"`
* **`make test`**: Builds and runs test executables.
  * Filter specific tests: `make test TESTS="test_one test_two" TEST_ARGS="--verbose"`
* **`make install`**: Installs binaries to `$(BINDIR)`, libraries to
`$(LIBDIR)`, and `.mod` files to `$(INCDIR)`.
* **`make uninstall`**: Removes all files installed by `make install`.
* **`make clean`**: Safely removes `$(BUILD_DIR)`.
* **`make distclean`**: Removes both `$(BUILD_DIR)` and `$(DEPS_DIR)`.
* **`make help`**: Prints available targets and common variables.

### Common Workflows & Overrides
```bash
# Keep going past compiler-specific failures in large demo suites
make -k -j 4

# Override compiler or append flags without regenerating the Makefile
make FC=ifx EXTRA_FFLAGS="-O3 -march=native"

# Stage an installation into a custom directory
make install PREFIX=/opt/my-fortran-pkg
```
