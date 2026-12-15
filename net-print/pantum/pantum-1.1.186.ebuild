# Copyright 1999-2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

inherit cmake udev unpacker

# Бинарники Pantum слинкованы с libjpeg.so.8 (символы LIBJPEG_8.0), а
# media-libs/libjpeg-turbo в Gentoo по умолчанию даёт только libjpeg.so.62.
# Чтобы не включать jpeg8-эмуляцию для всей системы, собираем приватную
# libjpeg.so.8 и кладём её в /opt/pantum/lib.
LJT_PV="3.2.1"
LJT_P="libjpeg-turbo-${LJT_PV}"

MY_PV="${PV//./_}"
# drivers.pantum.com отдаёт автоматическим клиентам JS-заглушку вместо архива,
# поэтому берём тот же архив с зеркала drivers.pantum.in.
PANTUM_URI_PATH="%E9%A9%B1%E5%8A%A8%E6%96%87%E4%BB%B6/4020/%E6%AC%A7%E6%B4%B2%E5%AD%90%E7%AB%99%E9%80%82%E9%85%8D%E8%8D%B7%E5%85%B0%E8%AF%AD20260520"

DESCRIPTION="CUPS and SANE drivers for Pantum printers and MFPs"
HOMEPAGE="
	https://global.pantum.com/support/
	https://www.pantum.ru/support/download/driver/
"
SRC_URI="
	https://drivers.pantum.in/userfiles/files/download/${PANTUM_URI_PATH}/Pantum%20Linux%20Driver%20V${MY_PV}.zip
		-> ${P}.zip
	https://github.com/libjpeg-turbo/libjpeg-turbo/releases/download/${LJT_PV}/${LJT_P}.tar.gz
"

# Содержимое deb-пакета из архива драйвера
S="${WORKDIR}/${P}"
CMAKE_USE_DIR="${WORKDIR}/${LJT_P}"

LICENSE="Pantum-EULA BSD IJG ZLIB"
SLOT="0"
KEYWORDS="-* ~amd64"
RESTRICT="bindist mirror strip"

RDEPEND="
	media-gfx/sane-backends
	net-print/cups
	net-print/cups-filters
	sys-libs/zlib
	virtual/libusb:1
"
BDEPEND="
	app-arch/unzip
	dev-lang/nasm
"

# Собственную libjpeg.so.8 собираем сами, остальное — готовые бинарники Pantum
QA_PREBUILT="
	opt/pantum/bin/*
	opt/pantum/lib/libscanlld_sane.so
	opt/pantum/lib/CMSlib/*
	usr/lib*/sane/libsane-pantum*
	usr/libexec/cups/filter/*
"

src_unpack() {
	unpack ${P}.zip ${LJT_P}.tar.gz

	mkdir "${S}" || die
	cd "${S}" || die
	unpack_deb "${WORKDIR}/Pantum Linux Driver V${PV}/Resources/pantum_${PV}-1_amd64.deb"
}

src_configure() {
	local mycmakeargs=(
		-DCMAKE_INSTALL_PREFIX="${EPREFIX}/opt/pantum"
		-DCMAKE_INSTALL_LIBDIR="${EPREFIX}/opt/pantum/lib"
		-DENABLE_SHARED=ON
		-DENABLE_STATIC=OFF
		-DWITH_JPEG8=ON
		-DWITH_TURBOJPEG=OFF
		-DWITH_TOOLS=OFF
		-DWITH_TESTS=OFF
		-DWITH_SIMD=ON
	)
	cmake_src_configure
}

src_install() {
	# Приватная libjpeg.so.8: оставляем только саму библиотеку
	# (cmake_src_install, а не ручной doins: при установке cmake заменяет
	# заглушку RPATH из дерева сборки на /opt/pantum/lib)
	cmake_src_install
	rm -r "${ED}"/opt/pantum/{include,lib/cmake,lib/pkgconfig} || die
	rm "${ED}"/opt/pantum/lib/libjpeg.so || die
	# документацию libjpeg-turbo eclass кладёт в /usr/share/doc/${PF}
	rm -r "${ED}"/usr/share/doc/${PF} || die
	newdoc "${CMAKE_USE_DIR}"/LICENSE.md libjpeg-turbo-LICENSE.md

	# ptqpdf и библиотеки сканера; права из deb (0755 у ptqpdf) сохраняем.
	# ippfilter (ipp-usb для USB-подключения через IPP и его systemd-юнит)
	# не ставим: он нужен только Ubuntu/Debian-сценарию из postinst.
	cp -dR --preserve=mode opt/pantum/bin opt/pantum/lib "${ED}"/opt/pantum/ || die

	# Гарантируем поиск libjpeg.so.8 и libscanlld_sane.so через ld.so.cache
	newenvd - 50pantum <<-EOF
		LDPATH="${EPREFIX}/opt/pantum/lib"
	EOF

	# SANE
	dodir /usr/$(get_libdir)/sane
	cp -dR --preserve=mode usr/lib/x86_64-linux-gnu/sane/. \
		"${ED}"/usr/$(get_libdir)/sane/ || die
	insinto /etc/sane.d
	doins etc/sane.d/*.conf
	insinto /etc/sane.d/dll.d
	doins etc/sane.d/dll.d/*

	udev_dorules etc/udev/rules.d/*.rules

	# CUPS
	exeinto /usr/libexec/cups/filter
	doexe usr/lib/cups/filter/*
	# PPD для BM2400/BP2400 ссылаются на фильтры, которых нет в deb
	dosym rastertoPantum /usr/libexec/cups/filter/BM2400
	dosym rastertoPantum /usr/libexec/cups/filter/BP2400

	insinto /usr/share/cups/model
	doins -r usr/share/cups/model/Pantum

	dodoc usr/share/doc/pantum/copyright
}

pkg_postinst() {
	udev_reload

	elog "После обновления перезапустите CUPS и пересоздайте очереди принтеров"
	elog "с PPD из /usr/share/cups/model/Pantum, если менялась версия драйвера."
	elog
	elog "Пакет ставит собственную libjpeg.so.8 в /opt/pantum/lib, поэтому"
	elog "media-libs/libjpeg-turbo больше не нужно собирать с -DWITH_JPEG8=1."
	elog "Если такая настройка есть в /etc/portage/package.env, её можно удалить"
	elog "и пересобрать media-libs/libjpeg-turbo."
}

pkg_postrm() {
	udev_reload
}
