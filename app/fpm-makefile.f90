program fpm_makefile
   use, intrinsic :: iso_fortran_env, only: stderr => error_unit, stdout => output_unit
   use fpm, only: build_model
   use fpm_command_line, only: fpm_build_settings
   use fpm_error, only: error_t, fpm_stop
   use fpm_manifest, only: get_package_data, package_config_t
   use fpm_model, only: fpm_model_t, FPM_SCOPE_TEST
   use fpm_targets, only: build_target_ptr, build_target_t, targets_from_sources, &
      FPM_TARGET_EXECUTABLE, FPM_TARGET_ARCHIVE, FPM_TARGET_SHARED, &
      FPM_TARGET_OBJECT, FPM_TARGET_C_OBJECT, FPM_TARGET_CPP_OBJECT
   use M_CLI2, only: set_args, sget
   implicit none

   type(package_config_t)              :: package
   type(fpm_build_settings)            :: settings
   type(fpm_model_t)                   :: model
   type(build_target_ptr), allocatable :: targets(:)
   type(error_t), allocatable          :: error
   character(len=:), allocatable       :: makefile_path, prefix
   integer                             :: unit

   ! 1. Parse CLI arguments via M_CLI2 into fpm_build_settings
   call parse_args(settings, makefile_path, prefix)

   ! 2. Read the root project's fpm.toml
   call get_package_data(package, "fpm.toml", error, apply_defaults=.true.)
   if (allocated(error)) call fpm_stop(1, error%message)

   ! 3. Construct the fpm package model using the passed-through compilers & flags
   settings%prune = .true.
   call build_model(model, settings, package, error)
   if (allocated(error)) call fpm_stop(1, error%message)

   ! 4. Resolve module dependencies, targets, and compile/link flags
   call targets_from_sources(targets, model, prune=settings%prune, &
      library=package%library, error=error)
   if (allocated(error)) call fpm_stop(1, error%message)

   ! 5. Write the portable Makefile
   open(newunit=unit, file=makefile_path, status="replace", action="write")
   call write_makefile(unit, model, targets, prefix)
   close(unit)

   write(stdout, '(a)') "Successfully generated " // makefile_path

contains

   subroutine parse_args(cfg, out_file, inst_prefix)
      type(fpm_build_settings), intent(out)      :: cfg
      character(len=:), allocatable, intent(out) :: out_file, inst_prefix
      character(len=:), allocatable              :: help_text(:), version_text(:)
      character(len=:), allocatable              :: temp
      character(len=256)                         :: env_val
      integer                                    :: env_len

help_text=[ CHARACTER(LEN=128) :: &
'NAME                                                                            ',&
'  fpm-makefile - generate a portable GNU Makefile from an fpm project           ',&
'                                                                                ',&
'SYNOPSIS                                                                        ',&
'  fpm makefile [OPTIONS]                                                        ',&
'  fpm-makefile [OPTIONS]                                                        ',&
'                                                                                ',&
'DESCRIPTION                                                                     ',&
'  fpm-makefile(1) is a Fortran Package Manager (fpm) plugin that parses         ',&
'  an fpm.toml manifest, resolves Fortran/C/C++ module dependencies,             ',&
'  and exports a standalone, portable GNU Makefile.                              ',&
'                                                                                ',&
'  Exporting a Makefile allows projects to be built in environments where fpm is ',&
'  not installed (once dependencies are fetched), or to take advantage of standard',&
'  Make capabilities such as parallel builds (make -j), keep-going builds across  ',&
'  multiple targets (make -k), custom install paths, and integration with system  ',&
'  packaging workflows.                                                           ',&
'                                                                                 ',&
'OPTIONS                                                                          ',&
'  --profile <name>   Select the fpm build profile (''debug'' or                  ',&
'                     ''release''). Defaults to ''debug''.                        ',&
'                                                                                 ',&
'  --build-dir <dir>  Specify the root build output directory. Defaults to        ',&
'                     ''build''.                                                  ',&
'                                                                                 ',&
'  --compiler <cmd>   Specify the Fortran compiler command (e.g., gfortran,       ',&
'                     ifx, nvfortran). Defaults to $FPM_FC, then $FC,             ',&
'                     then ''gfortran''.                                          ',&
'                                                                                 ',&
'  --c-compiler <cmd>  Specify the C compiler command. Defaults to $FPM_CC        ',&
'                      or $CC.                                                    ',&
'                                                                                 ',&
'  --cxx-compiler <cmd>  Specify the C++ compiler command. Defaults to            ',&
'                        $FPM_CXX or $CXX.                                        ',&
'                                                                                 ',&
'  --archiver <cmd>  Specify the static library archiver command. Defaults        ',&
'                    to $FPM_AR or $AR.                                           ',&
'                                                                                 ',&
'  --flag <flags>  Extra Fortran compiler flags to include in the generated       ',&
'                       rules. May be specified multiple times.                   ',&
'                                                                                 ',&
'  --c-flag <flags>  Extra C compiler flags to include in the generated           ',&
'                    rules. May be specified multiple times.                      ',&
'                                                                                 ',&
'  --cxx-flag <flags>  Extra C++ compiler flags to include in the generated       ',&
'                      rules. May be specified multiple times.                    ',&
'                                                                                 ',&
'  --link-flag <flags>  Extra linker flags to include in the generated            ',&
'                       rules. May be specified multiple times.                   ',&
'                                                                                 ',&
'  -o, --output <file>  Write the generated Makefile to <file>. Defaults to       ',&
'                       ''Makefile''.                                             ',&
'                                                                                 ',&
'  --prefix <dir>  Set the default installation prefix (PREFIX) in the            ',&
'                  generated Makefile. Defaults to ''$(HOME)/.local''.            ',&
'                                                                                 ',&
'  -h, --help     Display usage information and exit.                             ',&
'                                                                                 ',&
'  -u, --usage    Display a summary table of command-line options and             ',&
'                 defaults, then exit.                                            ',&
'                                                                                 ',&
'  -v, --version  Display version information and exit.                           ',&
'                                                                                 ',&
'GENERATED MAKEFILE TARGETS                                                       ',&
'  all     Build all libraries and non-test executables (default target).         ',&
'                                                                                 ',&
'  deps    Verify that external dependency directories exist under                ',&
'          DEPS_DIR, and attempt to fetch missing dependencies using              ',&
'          ''fpm update --fetch-only'' if fpm is available.                       ',&
'                                                                                 ',&
'  run     Build the project and run non-test executable(s). Use                  ',&
'          TARGET=<name> to select a specific executable and ARGS="..." to        ',&
'          pass runtime arguments.                                                ',&
'                                                                                 ',&
'  test    Build and run the project''s test suite. Use TESTS="..." to            ',&
'          filter specific test executables and TEST_ARGS="..." to pass           ',&
'          arguments to tests.                                                    ',&
'                                                                                 ',&
'  install    Install executables to BINDIR, libraries to LIBDIR, and             ',&
'             module (.mod) files to INCDIR.                                      ',&
'                                                                                 ',&
'  uninstall   Remove installed executables, libraries, and .mod files            ',&
'              from PREFIX.                                                       ',&
'                                                                                 ',&
'  clean       Safely remove build artifacts in BUILD_DIR.                        ',&
'                                                                                 ',&
'  distclean   Run clean and remove fetched dependencies in DEPS_DIR.             ',&
'                                                                                 ',&
'  help        Display a summary of available targets and configurable variables. ',&
'                                                                                 ',&
'GENERATED MAKEFILE VARIABLES                                                     ',&
'  FC, CC, CXX, AR                                                                ',&
'                                                                                 ',&
'    Compiler and archiver commands (overridable via environment or make CLI).    ',&
'                                                                                 ',&
'  EXTRA_FFLAGS, EXTRA_CFLAGS, EXTRA_CXXFLAGS, EXTRA_LDFLAGS                      ',&
'                                                                                 ',&
'    Additional compile or link flags appended at Make invocation time.           ',&
'                                                                                 ',&
'  BUILD_DIR                                                                      ',&
'                                                                                 ',&
'    Root build output directory (default: build/<compiler>).                     ',&
'                                                                                 ',&
'  DEPS_DIR                                                                       ',&
'                                                                                 ',&
'    External dependency directory (default: build/dependencies).                 ',&
'                                                                                 ',&
'  PREFIX                                                                         ',&
'                                                                                 ',&
'    Base installation directory (default: $(HOME)/.local).                       ',&
'                                                                                 ',&
'  BINDIR, LIBDIR, INCDIR                                                         ',&
'                                                                                 ',&
'    Installation directories for binaries ($(PREFIX)/bin), libraries             ',&
'    ($(PREFIX)/lib), and Fortran .mod files ($(PREFIX)/include).                 ',&
'                                                                                 ',&
'  TARGET, ARGS                                                                   ',&
'                                                                                 ',&
'    Target executable name and runtime arguments for ''make run''.               ',&
'                                                                                 ',&
'  TESTS, TEST_ARGS                                                               ',&
'                                                                                 ',&
'    Space-separated test filter list and runtime arguments for ''make            ',&
'    test''.                                                                      ',&
'                                                                                 ',&
'CONTRIBUTORS                                                                     ',&
'                                                                                 ',&
' * Developed with coding and debugging assistance from Gemini (Google).          ',&
'                                                                                 ',&
'   Portions of this plugin were generated with assistance from Gemini (Google).  ',&
'EXAMPLES                                                                         ',&
'  Generate a default debug Makefile and build in parallel:                       ',&
'                                                                                 ',&
'    fpm make                                                                     ',&
'    make -j$(nproc)                                                              ',&
'                                                                                 ',&
'  Generate a release Makefile using Intel''s ifx compiler:                       ',&
'                                                                                 ',&
'    fpm make --profile release --compiler ifx -o Makefile.ifx                    ',&
'    make -f Makefile.ifx                                                         ',&
'                                                                                 ',&
'  Keep building remaining programs even if some compiler-specific demos fail:    ',&
'                                                                                 ',&
'    make -k                                                                      ',&
'                                                                                 ',&
'  Build and run a specific executable with arguments:                            ',&
'                                                                                 ',&
'    make run TARGET=myprog ARGS="--verbose input.dat"                            ',&
'                                                                                 ',&
'  Install binaries, libraries, and .mod files to a custom prefix:                ',&
'                                                                                 ',&
'    make install PREFIX=/usr/local                                               ',&
'                                                                                 ',&
'SEE ALSO                                                                         ',&
'  fpm(1), make(1), gfortran(1)                                                   ',&
'']
version_text=[ CHARACTER(LEN=128) :: &
'@(#)PROGRAM:     fpm-makefile(1)      >',&
'@(#)DESCRIPTION: An fpm(1) plugin to generate a Makefile for an fpm project',&
'@(#)VERSION:     1.0 2026-12-04       >                                    ',&
'@(#)AUTHOR:      John S. Urban        >                                    ',&
'@(#)LICENSE:     MIT                  >                                    ',&
'']

      call set_args( '&
         --profile "debug" &
         --build-dir "build" &
         --compiler " " &
         --c-compiler " " &
         --cxx-compiler " " &
         --archiver " " &
         --flag:: " " &
         --c-flag:: " " &
         --cxx-flag:: " " &
         --link-flag:: " " &
         --output:o "Makefile" &
         --prefix "$(HOME)/.local" &
         ', &
         help_text=help_text, version_text=version_text)

      temp = sget("profile");      if (len_trim(temp) > 0) cfg%profile      = trim(temp)
      temp = sget("build-dir");    if (len_trim(temp) > 0) cfg%build_dir    = trim(temp)
      temp = sget("compiler");     if (len_trim(temp) > 0) cfg%compiler     = trim(temp)
      temp = sget("c-compiler");   if (len_trim(temp) > 0) cfg%c_compiler   = trim(temp)
      temp = sget("cxx-compiler"); if (len_trim(temp) > 0) cfg%cxx_compiler = trim(temp)
      temp = sget("archiver");     if (len_trim(temp) > 0) cfg%archiver     = trim(temp)
      temp = sget("flag");         if (len_trim(temp) > 0) cfg%flag         = trim(temp)
      temp = sget("c-flag");       if (len_trim(temp) > 0) cfg%cflag        = trim(temp)
      temp = sget("cxx-flag");     if (len_trim(temp) > 0) cfg%cxxflag      = trim(temp)
      temp = sget("link-flag");    if (len_trim(temp) > 0) cfg%ldflag       = trim(temp)

      ! Fall back to FPM_FC -> FC -> gfortran if no --compiler was passed
      if (.not. allocated(cfg%compiler)) then
         call get_environment_variable("FPM_FC", env_val, length=env_len)
         if (env_len > 0) then
            cfg%compiler = trim(env_val)
         else
            call get_environment_variable("FC", env_val, length=env_len)
            if (env_len > 0) then
               cfg%compiler = trim(env_val)
            else
               cfg%compiler = "gfortran"
            end if
         end if
      end if

      if (.not. allocated(cfg%c_compiler)) then
         call get_environment_variable("FPM_CC", env_val, length=env_len)
         if (env_len > 0) then
            cfg%c_compiler = trim(env_val)
         else
            call get_environment_variable("CC", env_val, length=env_len)
            if (env_len > 0) cfg%c_compiler = trim(env_val)
         end if
      end if

      if (.not. allocated(cfg%cxx_compiler)) then
         call get_environment_variable("FPM_CXX", env_val, length=env_len)
         if (env_len > 0) then
            cfg%cxx_compiler = trim(env_val)
         else
            call get_environment_variable("CXX", env_val, length=env_len)
            if (env_len > 0) cfg%cxx_compiler = trim(env_val)
         end if
      end if

      if (.not. allocated(cfg%archiver)) then
         call get_environment_variable("FPM_AR", env_val, length=env_len)
         if (env_len > 0) then
            cfg%archiver = trim(env_val)
         else
            call get_environment_variable("AR", env_val, length=env_len)
            if (env_len > 0) cfg%archiver = trim(env_val)
         end if
      end if

      out_file    = trim(sget("output"))
      inst_prefix = trim(sget("prefix"))

      if (.not. allocated(cfg%build_dir)) cfg%build_dir = "build"
      if (len_trim(out_file) == 0) out_file = "Makefile"
   end subroutine parse_args

   subroutine write_makefile(u, mdl, tgts, inst_prefix)
      integer, intent(in)                :: u
      type(fpm_model_t), intent(in)      :: mdl
      type(build_target_ptr), intent(in) :: tgts(:)
      character(len=*), intent(in)       :: inst_prefix
      integer                            :: i, j
      character(len=:), allocatable      :: build_dir, all_targets, run_targets, test_targets
      character(len=:), allocatable      :: deps_str, cmd, t_out, t_name
      character(len=:), allocatable      :: install_bins, install_libs
      character(len=:), allocatable      :: uninstall_files, mod_files, built_mods, dep_dirs
      character(len=1), parameter        :: nl_esc = achar(92)
      logical                            :: is_test

      build_dir = strip_trailing_slash(escape_path(mdl%build_prefix))
      if (len_trim(build_dir) == 0 .or. build_dir == "/") then
         build_dir = "build"
      end if

      write(u, '(a)') "# Auto-generated by fpm-makefile"
      write(u, '(a)') ".SUFFIXES:"
      write(u, '(a)') ""
      write(u, '(a)') "ifeq ($(origin FC),default)"
      write(u, '(a)') "FC = " // trim(mdl%compiler%fc)
      write(u, '(a)') "endif"
      write(u, '(a)') "ifeq ($(origin CC),default)"
      write(u, '(a)') "CC = " // trim(mdl%compiler%cc)
      write(u, '(a)') "endif"
      write(u, '(a)') "ifeq ($(origin CXX),default)"
      write(u, '(a)') "CXX = " // trim(mdl%compiler%cxx)
      write(u, '(a)') "endif"
      write(u, '(a)') "ifeq ($(origin AR),default)"
      write(u, '(a)') "AR = " // trim(mdl%archiver%ar)
      write(u, '(a)') "endif"
      write(u, '(a)') "FPM ?= fpm"
      write(u, '(a)') ""
      write(u, '(a)') "EXTRA_FFLAGS ?="
      write(u, '(a)') "EXTRA_CFLAGS ?="
      write(u, '(a)') "EXTRA_CXXFLAGS ?="
      write(u, '(a)') "EXTRA_LDFLAGS ?="
      write(u, '(a)') ""
      write(u, '(a)') "BUILD_DIR ?= " // build_dir
      write(u, '(a)') "DEPS_DIR ?= build/dependencies"
      write(u, '(a)') "PREFIX ?= " // trim(inst_prefix)
      write(u, '(a)') "BINDIR ?= $(PREFIX)/bin"
      write(u, '(a)') "LIBDIR ?= $(PREFIX)/lib"
      write(u, '(a)') "INCDIR ?= $(PREFIX)/include"
      write(u, '(a)') "TARGET ?="
      write(u, '(a)') "ARGS ?="
      write(u, '(a)') "TEST_ARGS ?="
      write(u, '(a)') "TESTS ?="
      write(u, '(a)') ""

      ! Collect external dependency directories
      dep_dirs = ""
      if (allocated(mdl%packages)) then
         do i = 2, size(mdl%packages)
            if (allocated(mdl%packages(i)%sources)) then
               if (size(mdl%packages(i)%sources) > 0) then
                  dep_dirs = dep_dirs // " " // &
                     make_dep_portable(get_package_root(mdl%packages(i)%sources(1)%file_name))
               end if
            end if
         end do
      end if

      all_targets = ""
      run_targets = ""
      test_targets = ""
      install_bins = ""
      install_libs = ""
      uninstall_files = ""
      mod_files = ""
      built_mods = ""
      do i = 1, size(tgts)
         associate(t => tgts(i)%ptr)
            if (t%skip) cycle
            t_out = make_portable(t%output_file, build_dir)
            is_test = is_test_target(t)
            if (allocated(t%source)) then
               if (.not. is_test .and. allocated(t%source%modules_provided)) then
                  do j = 1, size(t%source%modules_provided)
                     mod_files = mod_files // " $(INCDIR)/" // &
                        trim(t%source%modules_provided(j)%s) // ".mod"
                     built_mods = built_mods // " " // get_parent_dir(get_parent_dir(t_out)) // &
                        "/" // trim(t%source%modules_provided(j)%s) // ".mod"
                  end do
               end if
            end if
            select case (t%target_type)
             case (FPM_TARGET_EXECUTABLE)
               if (is_test) then
                  test_targets = test_targets // " " // t_out
               else
                  all_targets = all_targets // " " // t_out
                  run_targets = run_targets // " " // t_out
                  install_bins = install_bins // " " // t_out
                  uninstall_files = uninstall_files // " $(BINDIR)/" // get_basename(t_out)
               end if
             case (FPM_TARGET_ARCHIVE, FPM_TARGET_SHARED)
               all_targets = all_targets // " " // t_out
               install_libs = install_libs // " " // t_out
               uninstall_files = uninstall_files // " $(LIBDIR)/" // get_basename(t_out)
            end select
         end associate
      end do
      write(u, '(a)') ".PHONY: all deps run test install uninstall clean distclean help"
      write(u, '(a)') "all: deps" // all_targets
      write(u, '(a)') achar(9) // '@echo "That''s all folks!"'
      write(u, '(a)') ""
! Automatic dependency verification & fetching target
      write(u, '(a)') "deps:"
      if (len_trim(dep_dirs) > 0) then
         write(u, '(a)') achar(9) // '@missing=""; ' // nl_esc
         write(u, '(a)') achar(9) // 'for d in' // dep_dirs // '; do ' // nl_esc
         write(u, '(a)') achar(9) // '  if [ ! -d "$$d" ]; then missing="$$missing $$d"; fi; ' // nl_esc
         write(u, '(a)') achar(9) // 'done; ' // nl_esc
         write(u, '(a)') achar(9) // 'if [ -n "$$missing" ]; then ' // nl_esc
         write(u, '(a)') achar(9) // '  echo "Missing dependency directories:$$missing"; ' // nl_esc
         write(u, '(a)') achar(9) // '  if command -v $(FPM) >/dev/null 2>&1; then ' // nl_esc
         write(u, '(a)') achar(9) // '    echo "Fetching dependencies with $(FPM)..."; ' // nl_esc
         write(u, '(a)') achar(9) // '    $(FPM) update --fetch-only; ' // nl_esc
         write(u, '(a)') achar(9) // '  else ' // nl_esc
         write(u, '(a)') achar(9) // '    echo "Error: $(FPM) not found. Please provide:$$missing" >&2; ' // nl_esc
         write(u, '(a)') achar(9) // '    exit 1; ' // nl_esc
         write(u, '(a)') achar(9) // '  fi; ' // nl_esc
         write(u, '(a)') achar(9) // 'fi'
      else
         write(u, '(a)') achar(9) // "@:"
      end if
      write(u, '(a)') ""
! Run target (mirrors fpm run)
      write(u, '(a)') "run: all"
      if (len_trim(run_targets) > 0) then
         write(u, '(a)') achar(9) // '@matched=0; ' // nl_esc
         do i = 1, size(tgts)
            associate(t => tgts(i)%ptr)
               if (t%skip) cycle
               if (t%target_type == FPM_TARGET_EXECUTABLE) then
                  if (.not. is_test_target(t)) then
                     t_out = make_portable(t%output_file, build_dir)
                     t_name = get_basename(t_out)
                     write(u, '(a)') achar(9) // 'if [ -z "$(TARGET)" ] || [ "$(TARGET)" = "' // &
                        t_name // '" ]; then ' // nl_esc
                     write(u, '(a)') achar(9) // '  matched=1; echo "Running ' // t_name // '..." && ./' // &
                        t_out // ' $(ARGS); ' // nl_esc
                     write(u, '(a)') achar(9) // 'fi; ' // nl_esc
                  end if
               end if
            end associate
         end do
         write(u, '(a)') achar(9) // 'if [ "$$matched" -eq 0 ]; then ' // nl_esc
         write(u, '(a)') achar(9) // '  echo "Error: Executable ''$(TARGET)'' not found." >&2; exit 1; ' // nl_esc
         write(u, '(a)') achar(9) // 'fi'
      else
         write(u, '(a)') achar(9) // "@echo 'No executable targets found.'"
      end if
      write(u, '(a)') ""
! Test target
      write(u, '(a)') "test: deps" // test_targets
      if (len_trim(test_targets) > 0) then
         do i = 1, size(tgts)
            associate(t => tgts(i)%ptr)
               if (t%skip) cycle
               if (t%target_type == FPM_TARGET_EXECUTABLE) then
                  if (is_test_target(t)) then
                     t_out = make_portable(t%output_file, build_dir)
                     t_name = get_basename(t_out)
                     write(u, '(a)') achar(9) // '@if [ -z "$(TESTS)" ] || echo " $(TESTS) " | grep -q " ' // &
                        t_name // ' "; then ' // nl_esc
                     write(u, '(a)') achar(9) // '  echo "Running ' // t_name // '..." && ./' // &
                        t_out // ' $(TEST_ARGS); ' // nl_esc
                     write(u, '(a)') achar(9) // 'fi'
                  end if
               end if
            end associate
         end do
      else
         write(u, '(a)') achar(9) // "@echo 'No test targets found.'"
      end if
      write(u, '(a)') ""
! Install target
      write(u, '(a)') "install: all"
      if (len_trim(install_bins) > 0) then
         write(u, '(a)') achar(9) // "mkdir -p $(BINDIR)"
         write(u, '(a)') achar(9) // "install -m 755" // install_bins // " $(BINDIR)/"
      end if
      if (len_trim(install_libs) > 0) then
         write(u, '(a)') achar(9) // "mkdir -p $(LIBDIR) $(INCDIR)"
         write(u, '(a)') achar(9) // "install -m 644" // install_libs // " $(LIBDIR)/"
         if (len_trim(built_mods) > 0) then
            write(u, '(a)') achar(9) // "install -m 644" // built_mods // " $(INCDIR)/"
         end if
      end if
      write(u, '(a)') ""
! Uninstall target
      write(u, '(a)') "uninstall:"
      if (len_trim(uninstall_files) > 0 .or. len_trim(mod_files) > 0) then
         write(u, '(a)') achar(9) // "rm -f" // uninstall_files // mod_files
      else
         write(u, '(a)') achar(9) // "@echo 'Nothing to uninstall.'"
      end if
      write(u, '(a)') ""
! Emit rules for every build target
      do i = 1, size(tgts)
         associate(t => tgts(i)%ptr)
            if (t%skip) cycle
            deps_str = ""
            if (allocated(t%source)) then
               deps_str = deps_str // " " // make_portable(t%source%file_name, build_dir)
            end if
            if (allocated(t%dependencies)) then
               do j = 1, size(t%dependencies)
                  if (.not. t%dependencies(j)%ptr%skip) then
                     deps_str = deps_str // " " // &
                        make_portable(t%dependencies(j)%ptr%output_file, build_dir)
                  end if
               end do
            end if
            t_out = make_portable(t%output_file, build_dir)
            write(u, '(a)') t_out // ":" // deps_str
            write(u, '(a)') achar(9) // "@mkdir -p $(@D)"
            select case (t%target_type)
             case (FPM_TARGET_OBJECT)
               cmd = "$(FC) -c " // make_portable(trim(adjustl(t%compile_flags)), build_dir) // &
                  " $(EXTRA_FFLAGS) " // make_portable(t%source%file_name, build_dir) // " -o $@"
             case (FPM_TARGET_C_OBJECT)
               cmd = "$(CC) -c " // make_portable(trim(adjustl(t%compile_flags)), build_dir) // &
                  " $(EXTRA_CFLAGS) " // make_portable(t%source%file_name, build_dir) // " -o $@"
             case (FPM_TARGET_CPP_OBJECT)
               cmd = "$(CXX) -c " // make_portable(trim(adjustl(t%compile_flags)), build_dir) // &
                  " $(EXTRA_CXXFLAGS) " // make_portable(t%source%file_name, build_dir) // " -o $@"
             case (FPM_TARGET_ARCHIVE)
               cmd = "$(AR) $@ " // get_dep_objects(t, build_dir)
             case (FPM_TARGET_SHARED)
               cmd = "$(FC) -shared " // make_portable(trim(adjustl(t%compile_flags)), build_dir) // &
                  " $(EXTRA_FFLAGS) " // make_portable(trim(adjustl(t%link_flags)), build_dir) // &
                  " $(EXTRA_LDFLAGS) -o $@"
             case (FPM_TARGET_EXECUTABLE)
               cmd = "$(FC) " // make_portable(trim(adjustl(t%compile_flags)), build_dir) // &
                  " $(EXTRA_FFLAGS) " // make_portable(trim(adjustl(t%link_flags)), build_dir) // &
                  " $(EXTRA_LDFLAGS) -o $@"
             case default
               cmd = "@echo 'Skipping unknown target $@'"
            end select
            write(u, '(a)') achar(9) // cmd
            write(u, '(a)') ""
         end associate
      end do
! Clean & distclean rules with safety guards
      write(u, '(a)') "clean:"
      write(u, '(a)') achar(9) // '@if [ -z "$(BUILD_DIR)" ] || [ "$(BUILD_DIR)" = "/" ]; then ' // nl_esc
      write(u, '(a)') achar(9) // '  echo "Refusing to clean unsafe BUILD_DIR: $(BUILD_DIR)" >&2; exit 1; ' // nl_esc
      write(u, '(a)') achar(9) // 'fi'
      write(u, '(a)') achar(9) // "rm -rf $(BUILD_DIR)"
      write(u, '(a)') ""
      write(u, '(a)') "distclean: clean"
      write(u, '(a)') achar(9) // '@if [ -z "$(DEPS_DIR)" ] || [ "$(DEPS_DIR)" = "/" ]; then ' // nl_esc
      write(u, '(a)') achar(9) // '  echo "Refusing to clean unsafe DEPS_DIR: $(DEPS_DIR)" >&2; exit 1; ' // nl_esc
      write(u, '(a)') achar(9) // 'fi'
      write(u, '(a)') achar(9) // "rm -rf $(DEPS_DIR)"
      write(u, '(a)') ""
! Help target
      write(u, '(a)') "help:"
      write(u, '(a)') achar(9) // '@echo "Available targets:"'
      write(u, '(a)') achar(9) // '@echo "  all        Build all libraries and executables (default)"'
      write(u, '(a)') achar(9) // '@echo "  deps       Verify dependencies and fetch missing ones with fpm"'
      write(u, '(a)') achar(9) // '@echo "  run        Build and run executable(s) (use TARGET= ARGS=''...'')"'
      write(u, '(a)') achar(9) // '@echo "  test       Build and run test suite (use TESTS=''...'' TEST_ARGS=''...'')"'
      write(u, '(a)') achar(9) // '@echo "  install    Install binaries, libraries, and .mod files to PREFIX"'
      write(u, '(a)') achar(9) // '@echo "  uninstall  Remove installed files from PREFIX"'
      write(u, '(a)') achar(9) // '@echo "  clean      Remove build artifacts in BUILD_DIR"'
      write(u, '(a)') achar(9) // '@echo "  distclean  Remove build artifacts and fetched dependencies (DEPS_DIR)"'
      write(u, '(a)') achar(9) // '@echo "  help       Display this help message"'
      write(u, '(a)') achar(9) // '@echo ""'
      write(u, '(a)') achar(9) // '@echo "Common variables:"'
      write(u, '(a)') achar(9) // '@echo "  FC=$(FC)  PREFIX=$(PREFIX)  BUILD_DIR=$(BUILD_DIR)"'
      write(u, '(a)') achar(9) // '@echo "  EXTRA_FFLAGS, EXTRA_CFLAGS, EXTRA_CXXFLAGS, EXTRA_LDFLAGS"'
   end subroutine write_makefile

   pure logical function is_test_target(t) result(res)
      type(build_target_t), intent(in) :: t
      integer :: k
      res = .false.
      if (allocated(t%source)) then
         res = (t%source%unit_scope == FPM_SCOPE_TEST)
         return
      end if
      if (allocated(t%dependencies)) then
         do k = 1, size(t%dependencies)
            if (allocated(t%dependencies(k)%ptr%source)) then
               if (t%dependencies(k)%ptr%source%unit_scope == FPM_SCOPE_TEST) then
                  res = .true.
                  return
               end if
            end if
         end do
      end if
   end function is_test_target

   function get_dep_objects(t, build_dir) result(objs)
      type(build_target_t), intent(in) :: t
      character(len=*), intent(in)     :: build_dir
      character(len=:), allocatable    :: objs
      integer                          :: k
      objs = ""
      if (.not. allocated(t%dependencies)) return
      do k = 1, size(t%dependencies)
         if (.not. t%dependencies(k)%ptr%skip) then
            objs = objs // " " // make_portable(t%dependencies(k)%ptr%output_file, build_dir)
         end if
      end do
      objs = trim(adjustl(objs))
   end function get_dep_objects

   pure function get_package_root(src_path) result(root)
      character(len=*), intent(in)  :: src_path
      character(len=:), allocatable :: norm, root
      integer                       :: idx, slash_count
      norm = escape_path(src_path)
      if (index(norm, "build/dependencies/") == 1) then
         slash_count = 0
         do idx = 1, len(norm)
            if (norm(idx:idx) == '/') then
               slash_count = slash_count + 1
               if (slash_count == 3) then
                  root = norm(1:idx-1)
                  return
               end if
            end if
         end do
      end if
      root = get_parent_dir(norm)
   end function get_package_root

   pure function make_dep_portable(str) result(res)
      character(len=*), intent(in)  :: str
      character(len=:), allocatable :: res
      res = replace_prefix(escape_path(str), "build/dependencies", "$(DEPS_DIR)")
   end function make_dep_portable

   pure function make_portable(str, build_dir) result(res)
      character(len=*), intent(in)  :: str, build_dir
      character(len=:), allocatable :: res
      res = replace_prefix(escape_path(str), "build/dependencies", "$(DEPS_DIR)")
      res = replace_prefix(res, build_dir, "$(BUILD_DIR)")
   end function make_portable

   pure function replace_prefix(str, old_sub, new_sub) result(res)
      character(len=*), intent(in)  :: str, old_sub, new_sub
      character(len=:), allocatable :: res
      integer                       :: pos, old_len
      logical                       :: at_token_start
      old_len = len(old_sub)
      if (old_len == 0) then
         res = str
         return
      end if
      res = ""
      pos = 1
      do
         if (pos > len(str)) exit
         at_token_start = (pos == 1)
         if (.not. at_token_start) then
            at_token_start = (str(pos-1:pos-1) == ' ' .or. str(pos-1:pos-1) == '=')
         end if
         if (.not. at_token_start .and. pos > 2) then
            at_token_start = (str(pos-2:pos-1) == '-I' .or. str(pos-2:pos-1) == '-J')
         end if
         if (at_token_start .and. pos + old_len - 1 <= len(str)) then
            if (str(pos:pos+old_len-1) == old_sub) then
               res = res // new_sub
               pos = pos + old_len
               cycle
            end if
         end if
         res = res // str(pos:pos)
         pos = pos + 1
      end do
   end function replace_prefix

   pure function strip_trailing_slash(path) result(res)
      character(len=*), intent(in)  :: path
      character(len=:), allocatable :: res
      integer                       :: n
      res = trim(path)
      n = len(res)
      do while (n > 1 .and. res(n:n) == '/')
         n = n - 1
      end do
      res = res(1:n)
   end function strip_trailing_slash

   pure function get_basename(path) result(base)
      character(len=*), intent(in)  :: path
      character(len=:), allocatable :: base
      integer                       :: idx
      idx = index(path, '/', back=.true.)
      if (idx > 0 .and. idx < len_trim(path)) then
         base = trim(path(idx+1:))
      else
         base = trim(path)
      end if
   end function get_basename

   pure function get_parent_dir(path) result(dir)
      character(len=*), intent(in)  :: path
      character(len=:), allocatable :: dir
      integer                       :: idx
      idx = index(path, '/', back=.true.)
      if (idx > 1) then
         dir = path(1:idx-1)
      else
         dir = "."
      end if
   end function get_parent_dir

   pure function escape_path(path) result(res)
      character(len=*), intent(in)  :: path
      character(len=:), allocatable :: res
      integer                       :: k
      res = ""
      do k = 1, len_trim(path)
         if (path(k:k) == achar(92)) then
            res = res // '/'
         else
            res = res // path(k:k)
         end if
      end do
   end function escape_path

!
!      ━━┳━━        ━┓                   ┏━━━━━┓           ━┳━   ━┳━         ━┓
!        ┃           ┃                   ┃     ┃            ┃     ┃           ┃
!        ┃           ┃                   ┃                  ┃     ┃           ┃
!        ┃   ┏━━━━┓  ┣━━━┓  ━┳━━━┓       ┃                  ┃     ┃  ━━┳━━━┓  ┣━━━━┓  ━━━━┓  ━┳━━━┓
!        ┃   ┃    ┃  ┃   ┃   ┃   ┃       ┗━━━━━┓            ┃     ┃    ┃   ┃  ┃    ┃      ┃   ┃   ┃
!        ┃   ┃    ┃  ┃   ┃   ┃   ┃             ┃            ┃     ┃    ┃      ┃    ┃ ┏━━━━┫   ┃   ┃
!  ┃     ┃   ┃    ┃  ┃   ┃   ┃   ┃             ┃            ┃     ┃    ┃      ┃    ┃ ┃    ┃   ┃   ┃
!  ┃     ┃   ┃    ┃  ┃   ┃   ┃   ┃       ┃     ┃    ┏┓      ┃     ┃    ┃      ┃    ┃ ┃    ┃   ┃   ┃
!  ┗━━━━━┛   ┗━━━━┛ ━┻━ ━┻━ ━┻━ ━┻━      ┗━━━━━┛    ┗┛      ┗━━━━━┛  ━━┻━━   ━┻━━━━┛ ┗━━━━┻━ ━┻━ ━┻━
!
end program fpm_makefile
