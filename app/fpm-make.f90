program fpm_makefile
    use, intrinsic :: iso_fortran_env, only: stderr => error_unit, stdout => output_unit
    use fpm, only: build_model
    use fpm_command_line, only: fpm_build_settings
    use fpm_error, only: error_t, fpm_stop
    use fpm_manifest, only: get_package_data, package_config_t
    use fpm_model, only: fpm_model_t
    use fpm_sources, only: FPM_SCOPE_TEST
    use fpm_targets, only: build_target_ptr, build_target_t, targets_from_sources, &
        FPM_TARGET_EXECUTABLE, FPM_TARGET_ARCHIVE, FPM_TARGET_SHARED, &
        FPM_TARGET_OBJECT, FPM_TARGET_C_OBJECT, FPM_TARGET_CPP_OBJECT
    implicit none

    type(package_config_t) :: package
    type(fpm_build_settings) :: settings
    type(fpm_model_t) :: model
    type(build_target_ptr), allocatable :: targets(:)
    type(error_t), allocatable :: error
    character(len=:), allocatable :: makefile_path, prefix
    integer :: unit

    ! 1. Parse CLI arguments directly into fpm_build_settings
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
        type(fpm_build_settings), intent(out) :: cfg
        character(len=:), allocatable, intent(out) :: out_file, inst_prefix
        integer :: argc, idx
        character(len=1024) :: arg

        ! Initialize defaults
        cfg%profile = "debug"
        cfg%compiler = ""
        cfg%c_compiler = ""
        cfg%cxx_compiler = ""
        cfg%archiver = ""
        cfg%flag = ""
        cfg%c_flag = ""
        cfg%cxx_flag = ""
        cfg%link_flag = ""

        out_file = "Makefile"
        inst_prefix = "$(HOME)/.local"

        argc = command_argument_count()
        idx = 1
        do while (idx <= argc)
            call get_command_argument(idx, arg)
            select case (trim(arg))
            case ("--profile")
                call next_arg(idx, argc, arg)
                cfg%profile = trim(arg)
            case ("--compiler")
                call next_arg(idx, argc, arg)
                cfg%compiler = trim(arg)
            case ("--c-compiler")
                call next_arg(idx, argc, arg)
                cfg%c_compiler = trim(arg)
            case ("--cxx-compiler")
                call next_arg(idx, argc, arg)
                cfg%cxx_compiler = trim(arg)
            case ("--archiver")
                call next_arg(idx, argc, arg)
                cfg%archiver = trim(arg)
            case ("--flag")
                call next_arg(idx, argc, arg)
                cfg%flag = append_flag(cfg%flag, trim(arg))
            case ("--c-flag")
                call next_arg(idx, argc, arg)
                cfg%c_flag = append_flag(cfg%c_flag, trim(arg))
            case ("--cxx-flag")
                call next_arg(idx, argc, arg)
                cfg%cxx_flag = append_flag(cfg%cxx_flag, trim(arg))
            case ("--link-flag")
                call next_arg(idx, argc, arg)
                cfg%link_flag = append_flag(cfg%link_flag, trim(arg))
            case ("-o", "--output")
                call next_arg(idx, argc, arg)
                out_file = trim(arg)
            case ("--prefix")
                call next_arg(idx, argc, arg)
                inst_prefix = trim(arg)
            case ("-h", "--help")
                call print_help()
                stop 0
            case default
                write(stderr, '(a)') "Error: Unknown option '" // trim(arg) // "'"
                call print_help()
                stop 1
            end select
            idx = idx + 1
        end do
    end subroutine parse_args

    subroutine next_arg(idx, argc, val)
        integer, intent(inout) :: idx
        integer, intent(in) :: argc
        character(len=*), intent(out) :: val
        if (idx >= argc) then
            write(stderr, '(a)') "Error: Missing value for CLI flag."
            stop 1
        end if
        idx = idx + 1
        call get_command_argument(idx, val)
    end subroutine next_arg

    pure function append_flag(existing, addition) result(res)
        character(len=*), intent(in) :: existing, addition
        character(len=:), allocatable :: res
        if (len_trim(existing) == 0) then
            res = trim(addition)
        else
            res = trim(existing) // " " // trim(addition)
        end if
    end function append_flag

    subroutine print_help()
        write(stdout, '(a)') "Usage: fpm makefile [OPTIONS]"
        write(stdout, '(a)') ""
        write(stdout, '(a)') "Options:"
        write(stdout, '(a)') "  --profile <name>       Build profile ('debug' or 'release', default: debug)"
        write(stdout, '(a)') "  --compiler <cmd>       Fortran compiler command (e.g. gfortran, ifx)"
        write(stdout, '(a)') "  --c-compiler <cmd>     C compiler command"
        write(stdout, '(a)') "  --cxx-compiler <cmd>   C++ compiler command"
        write(stdout, '(a)') "  --archiver <cmd>       Archiver command (e.g. ar)"
        write(stdout, '(a)') "  --flag <flags>         Extra Fortran compiler flags (repeatable)"
        write(stdout, '(a)') "  --c-flag <flags>       Extra C compiler flags (repeatable)"
        write(stdout, '(a)') "  --cxx-flag <flags>     Extra C++ compiler flags (repeatable)"
        write(stdout, '(a)') "  --link-flag <flags>    Extra linker flags (repeatable)"
        write(stdout, '(a)') "  -o, --output <file>    Output Makefile path (default: Makefile)"
        write(stdout, '(a)') "  --prefix <dir>         Default install prefix (default: $(HOME)/.local)"
        write(stdout, '(a)') "  -h, --help             Show this help message"
    end subroutine print_help

    subroutine write_makefile(u, mdl, tgts, inst_prefix)
        integer, intent(in) :: u
        type(fpm_model_t), intent(in) :: mdl
        type(build_target_ptr), intent(in) :: tgts(:)
        character(len=*), intent(in) :: inst_prefix
        integer :: i, j
        character(len=:), allocatable :: build_dir, all_targets, test_targets
        character(len=:), allocatable :: deps_str, cmd, t_out, t_name
        character(len=:), allocatable :: install_bins, install_libs, mod_dir
        character(len=:), allocatable :: uninstall_files, mod_files, dep_dirs
        logical :: is_test

        build_dir = escape_path(mdl%build_prefix)

        write(u, '(a)') "# Auto-generated by fpm-makefile"
        write(u, '(a)') ".SUFFIXES:"
        write(u, '(a)') ""
        write(u, '(a)') "FC ?= " // trim(mdl%compiler%fc)
        write(u, '(a)') "CC ?= " // trim(mdl%compiler%cc)
        write(u, '(a)') "CXX ?= " // trim(mdl%compiler%cxx)
        write(u, '(a)') "AR ?= " // trim(mdl%archiver%ar)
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
        test_targets = ""
        install_bins = ""
        install_libs = ""
        uninstall_files = ""
        mod_files = ""
        mod_dir = ""

        do i = 1, size(tgts)
            associate(t => tgts(i)%ptr)
                if (t%skip) cycle

                is_test = .false.
                if (allocated(t%source)) then
                    is_test = (t%source%unit_scope == FPM_SCOPE_TEST)
                    if (.not. is_test .and. allocated(t%source%modules_provided)) then
                        do j = 1, size(t%source%modules_provided)
                            mod_files = mod_files // " $(INCDIR)/" // &
                                        trim(t%source%modules_provided(j)%s) // ".mod"
                        end do
                    end if
                end if

                t_out = make_portable(t%output_file, build_dir)

                select case (t%target_type)
                case (FPM_TARGET_EXECUTABLE)
                    if (is_test) then
                        test_targets = test_targets // " " // t_out
                    else
                        all_targets = all_targets // " " // t_out

Use code with caution.
install_bins = install_bins // " " // t_out
uninstall_files = uninstall_files // " $(BINDIR)/" // get_basename(t_out)
end if
case (FPM_TARGET_ARCHIVE, FPM_TARGET_SHARED)
all_targets = all_targets // " " // t_out
install_libs = install_libs // " " // t_out
uninstall_files = uninstall_files // " $(LIBDIR)/" // get_basename(t_out)
if (len(mod_dir) == 0) then
mod_dir = get_parent_dir(t_out)
end if
end select
end associate
end do
write(u, '(a)') ".PHONY: all deps test install uninstall clean distclean"
write(u, '(a)') "all: deps" // all_targets
write(u, '(a)') ""
! Automatic dependency verification & fetching target
write(u, '(a)') "deps:"
if (len_trim(dep_dirs) > 0) then
write(u, '(a)') achar(9) // '@missing=""; '
write(u, '(a)') achar(9) // 'for d in' // dep_dirs // '; do '
write(u, '(a)') achar(9) // ' if [ ! -d "$$d" ]; then missing="$$missing $$d"; fi; '
write(u, '(a)') achar(9) // 'done; '
write(u, '(a)') achar(9) // 'if [ -n "$$missing" ]; then '
write(u, '(a)') achar(9) // ' echo "Missing dependency directories:$$missing"; '
write(u, '(a)') achar(9) // ' if command -v $(FPM) >/dev/null 2>&1; then '
write(u, '(a)') achar(9) // ' echo "Fetching dependencies with $(FPM)..."; '
write(u, '(a)') achar(9) // ' $(FPM) update --fetch-only; '
write(u, '(a)') achar(9) // ' else '
write(u, '(a)') achar(9) // ' echo "Error: $(FPM) not found. Please provide:$$missing" >&2; '
write(u, '(a)') achar(9) // ' exit 1; '
write(u, '(a)') achar(9) // ' fi; '
write(u, '(a)') achar(9) // 'fi'
else
write(u, '(a)') achar(9) // "@:"
end if
write(u, '(a)') ""
! Test target
write(u, '(a)') "test: deps" // test_targets
if (len_trim(test_targets) > 0) then
do i = 1, size(tgts)
associate(t => tgts(i)%ptr)
if (t%skip) cycle
if (t%target_type == FPM_TARGET_EXECUTABLE .and. allocated(t%source)) then
if (t%source%unit_scope == FPM_SCOPE_TEST) then
t_out = make_portable(t%output_file, build_dir)
t_name = get_basename(t_out)
write(u, '(a)') achar(9) // '@if [ -z "$(TESTS)" ] || echo " $(TESTS) " | grep -q " ' // &
t_name // ' "; then '
write(u, '(a)') achar(9) // ' echo "Running ' // t_name // '..." && ./' // &
t_out // ' $(TEST_ARGS); '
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
if (len_trim(mod_dir) > 0) then
write(u, '(a)') achar(9) // "-cp -f " // mod_dir // "/*.mod $(INCDIR)/ 2>/dev/null || true"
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
cmd = "$(AR) rs $@ " // get_dep_objects(t, build_dir)
case (FPM_TARGET_SHARED)
cmd = "$(FC) -shared " // make_portable(trim(adjustl(t%compile_flags)), build_dir) // &
" $(EXTRA_FFLAGS) " // make_portable(trim(adjustl(t%link_flags)), build_dir) // &
" $(EXTRA_LDFLAGS) -o $@"
case (FPM_TARGET_EXECUTABLE)
cmd = "$(FC) " // make_portable(trim(adjustl(t%compile_flags)), build_dir) // &
" $(EXTRA_FFLAGS) " // make_portable(t%dependencies(1)%ptr%output_file, build_dir) // &
" " // make_portable(trim(adjustl(t%link_flags)), build_dir) // &
" $(EXTRA_LDFLAGS) -o $@"
case default
cmd = "@echo 'Skipping unknown target $@'"
end select
write(u, '(a)') achar(9) // cmd
write(u, '(a)') ""
end associate
end do
! Clean & distclean rules
write(u, '(a)') "clean:"
write(u, '(a)') achar(9) // "rm -rf $(BUILD_DIR)"
write(u, '(a)') ""
write(u, '(a)') "distclean: clean"
write(u, '(a)') achar(9) // "rm -rf $(DEPS_DIR)"
end subroutine write_makefile
function get_dep_objects(t, build_dir) result(objs)
type(build_target_t), intent(in) :: t
character(len=*), intent(in) :: build_dir
character(len=:), allocatable :: objs
integer :: k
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
character(len=*), intent(in) :: src_path
character(len=:), allocatable :: norm, root
integer :: idx, slash_count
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
character(len=*), intent(in) :: str
character(len=:), allocatable :: res
res = replace_substr(escape_path(str), "build/dependencies", "$(DEPS_DIR)")
end function make_dep_portable
pure function make_portable(str, build_dir) result(res)
character(len=*), intent(in) :: str, build_dir
character(len=:), allocatable :: res
res = replace_substr(escape_path(str), build_dir, "$(BUILD_DIR)")
res = replace_substr(res, "build/dependencies", "$(DEPS_DIR)")
end function make_portable
pure function replace_substr(str, old_sub, new_sub) result(res)
character(len=*), intent(in) :: str, old_sub, new_sub
character(len=:), allocatable :: res
integer :: pos, old_len
old_len = len(old_sub)
if (old_len == 0) then
res = str
return
end if
res = ""
pos = 1
do
if (pos > len(str)) exit
if (pos + old_len - 1 <= len(str)) then
if (str(pos:pos+old_len-1) == old_sub) then
res = res // new_sub
pos = pos + old_len
cycle
end if
end if
res = res // str(pos:pos)
pos = pos + 1
end do
end function replace_substr
pure function get_basename(path) result(base)
character(len=*), intent(in) :: path
character(len=:), allocatable :: base
integer :: idx
idx = index(path, '/', back=.true.)
if (idx > 0 .and. idx < len_trim(path)) then
base = trim(path(idx+1:))
else
base = trim(path)
end if
end function get_basename
pure function get_parent_dir(path) result(dir)
character(len=*), intent(in) :: path
character(len=:), allocatable :: dir
integer :: idx
idx = index(path, '/', back=.true.)
if (idx > 1) then
dir = path(1:idx-1)
else
dir = "."
end if
end function get_parent_dir
pure function escape_path(path) result(res)
character(len=*), intent(in) :: path
character(len=:), allocatable :: res
integer :: k
res = ""
do k = 1, len_trim(path)
if (path(k:k) == '') then
res = res // '/'
else
res = res // path(k:k)
end if
end do
end function escape_path
end program fpm_makefile
