/* casca estática no padrão AppImage: não usa libc dinâmica, mas lança
   um filho que PRECISA da glibc — o glibc-run roda isto no namespace
   pra o filho herdar o loader (tests/run-tests.sh) */
#include <unistd.h>

int main(int argc, char **argv)
{
	if (argc < 2)
		return 2;
	execv(argv[1], &argv[1]);
	return 127;
}
