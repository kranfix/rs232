CC=gcc
CXX=g++
CFLAGS=-Wall
dir=rs232
PKG=.build/${dir}.o
PKGCC=.build/${dir}cc.o

OS=linux
TEST=.build/test
SAMPLE=.build/sample
SRC=${dir}.cc ${dir}.h ${dir}_${OS}.c ${dir}_${OS}.cc

# C library (rs232.cc compiled as C)
build: ${PKG}

# C++ library (rs232.cc compiled as C++)
buildcc: ${PKGCC}

${PKG}: ${SRC} | .build
	${CC} ${CFLAGS} -x c -c $< -o $@

${PKGCC}: ${SRC} | .build
	${CXX} ${CFLAGS} -x c++ -c $< -o $@

.build:
	mkdir .build

test: ${TEST}
	./${TEST}

sample: ${SAMPLE}
	./${SAMPLE}

${TEST}: test_${OS}.c ${PKG}
	${CC} ${CFLAGS} $^ -o $@

${SAMPLE}: sample_${OS}.c ${PKG}
	${CC} ${CFLAGS} $^ -o $@

clean:
	rm -f ${PKG} ${PKGCC}

cleantest:
	rm -f ${TEST}

cleansample:
	rm -f ${SAMPLE}

cleanall:
	rm -rf .build

.PHONY: build buildcc test sample clean cleantest cleansample cleanall
