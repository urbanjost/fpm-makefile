module make
  implicit none
  private

  public :: say_hello
contains
  subroutine say_hello
    print *, "Hello, make!"
  end subroutine say_hello
end module make
