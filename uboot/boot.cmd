# MBR-only SD. Sectors 8..10 precede SPL at sector 16.
setenv fdtfile sun50i-h618-bananapi-m4-zero.dtb
setenv consoles "console=ttyS0,115200 console=ttyGS0 earlycon"
if test -e mmc 0:1 marvin.ab; then
    if mmc dev 0 && mmc read ${loadaddr} 8 3; then
        setexpr pending ${loadaddr} + 200
        setexpr backup ${loadaddr} + 400
        setenv readslot 'if itest.l *${ptr} == 0x4141564d; then setenv slot 2; elif itest.l *${ptr} == 0x4242564d; then setenv slot 3; fi'
        setenv slot
        setenv ptr ${loadaddr}
        run readslot
        if test -z "${slot}"; then
            setenv ptr ${backup}
            run readslot
        fi
        if test -n "${slot}"; then
            setenv good ${slot}
            setenv trial 0
            setenv ptr ${pending}
            run readslot
            if test "${slot}" != "${good}"; then
                mw.l ${pending} 0 80
                if mmc write ${pending} 9 1 && mmc read ${pending} 9 1 && itest.l *${pending} == 0; then
                    setenv trial 1
                else
                    setenv slot ${good}
                fi
            fi
            if part start mmc 0 ${slot} base && part size mmc 0 ${slot} length && part uuid mmc 0:${slot} uuid; then
                setexpr end ${base} + ${length}
                setexpr kernel ${end} - 20000
                setexpr dtb ${end} - 800
                setenv bootargs "${consoles} root=PARTUUID=${uuid} rootwait=20 init=/gokrazy/init panic=10 oops=panic marvin.slot=${slot} marvin.trial=${trial}"
                echo "Marvin: slot ${slot}, trial ${trial}"
                if mmc read ${kernel_addr_r} ${kernel} 1f800 && mmc read ${fdt_addr_r} ${dtb} 800; then
                    if test "${trial}" = "1"; then
                        if wdt dev watchdog@30090a0 && wdt start 16000; then
                            booti ${kernel_addr_r} - ${fdt_addr_r}
                        fi
                    else
                        booti ${kernel_addr_r} - ${fdt_addr_r}
                    fi
                fi
            fi
        fi
    fi
    reset
fi
if load mmc 0:1 ${kernel_addr_r} vmlinuz; then
	echo "Marvin: gokrazy image"
	setenv rootdev /dev/mmcblk0p2
	if part uuid mmc 0:2 rootpartuuid; then
		if test -n "${rootpartuuid}"; then
			setenv rootdev "PARTUUID=${rootpartuuid}"
		fi
	fi
	echo "Marvin: root=${rootdev}"
	setenv bootargs "${consoles} root=${rootdev} rootwait init=/gokrazy/init panic=10 oops=panic"
	load mmc 0:1 ${fdt_addr_r} ${fdtfile} || load mmc 0:1 ${fdt_addr_r} allwinner/${fdtfile}
else
	echo "Marvin: bring-up card, no root file system"
	setenv bootargs "${consoles} rootwait panic=10"
	load mmc 0:1 ${kernel_addr_r} Image || echo "Marvin: no kernel found"
	load mmc 0:1 ${fdt_addr_r} allwinner/${fdtfile} || echo "Marvin: DTB not found"
fi

echo "Marvin: booting ${fdtfile}"
booti ${kernel_addr_r} - ${fdt_addr_r}
