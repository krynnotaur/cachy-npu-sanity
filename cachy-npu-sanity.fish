clear
begin
    set h (set_color -o brblue)
    set ok (set_color -o brgreen)
    set warn (set_color -o yellow)
    set err (set_color -o red)
    set r (set_color normal)

    echo $h"=== BUILD & SDK BINARIES ==="$r
    for bin in \
        hipcc amdclang++ amd-smi vulkaninfo glslc xrt-smi protoc flm llama-cli llama-server \
        lemond lemonade mojo max python uv pixi gcc cmake ninja
        if type -q $bin
            set p (command -s $bin)
            if test "$bin" = "vulkaninfo"
                set v (vulkaninfo --summary 2>/dev/null | grep "Vulkan Instance Version:" | string trim)
            else if test "$bin" = "amd-smi"
                set v (amd-smi version 2>/dev/null | head -n 1 | string replace -r '\+unknown' '' | string replace -r ' \| amdgpu version:.*' '' | string trim)
            else if string match -q "llama-*" "$bin"
                set v ($bin --version 2>&1 | grep -m1 "^version:" | string trim)
            else
                set v ($bin --version 2>/dev/null | head -n 1 | string trim)
            end
            set v (string replace -ra '\s+' ' ' -- "$v")
            printf "%-13s : %s (%s)\n" $bin $p "$v"
        else
            printf "%-13s : %s[FIX_HERE: missing]%s\n" $bin $err $r
        end
    end

    echo -e "\n"$h"=== C++ / XRT / LINKER FILES & HEADERS ==="$r
    for item in \
        "Boost:/usr/include/boost/version.hpp" \
        "Protobuf:/usr/include/google/protobuf/stubs/common.h" \
        "OpenCL:/usr/include/CL/cl.h" \
        "pybind11:/usr/include/pybind11/pybind11.h" \
        "libdrm:/usr/include/libdrm/drm.h" \
        "XRT-Device-H:/opt/xilinx/xrt/include/xrt/xrt_device.h" \
        "XRT-BO-H:/opt/xilinx/xrt/include/xrt/xrt_bo.h" \
        "XRT-CoreUtil:/opt/xilinx/xrt/lib/libxrt_coreutil.so" \
        "ld-usr-local:/etc/ld.so.conf.d/usr-local.conf" \
        "ld-fastflowlm:/etc/ld.so.conf.d/fastflowlm.conf" \
        "ld-xrt:/etc/ld.so.conf.d/xrt.conf"
        set kv (string split -m1 ":" $item)
        if test -s $kv[2]
            printf "%-13s : %s (present, non-empty)\n" $kv[1] $kv[2]
        else if test -e $kv[2]
            printf "%-13s : %s[FIX_HERE: 0-byte or broken link %s]%s\n" $kv[1] $err $kv[2] $r
        else
            printf "%-13s : %s[FIX_HERE: missing %s]%s\n" $kv[1] $err $kv[2] $r
        end
    end
    pacman -Q boost boost-libs protobuf opencl-headers ocl-icd pybind11 xrt-base xrt-npu xrt-plugin-amdxdna 2>/dev/null | sed 's/^/  pkg: /'

    echo -e "\n"$h"=== PACMAN IGNOREPKG & RUNTIME GUARD ==="$r
    set ign (grep -E "^[[:space:]]*IgnorePkg[[:space:]]*=" /etc/pacman.conf)
    for pkg in xrt-base xrt-npu xrt-plugin-amdxdna
        if string match -q "*$pkg*" "$ign"
            printf "IgnorePkg     : %s pinned\n" $pkg
        else
            printf "IgnorePkg     : %s[FIX_HERE: %s NOT pinned in /etc/pacman.conf]%s\n" $err $pkg $r
        end
    end
    if test -c /dev/accel/accel0
        echo "NPU Device    : /dev/accel/accel0 (present)"
    else
        echo $err"[FIX_HERE: /dev/accel/accel0 missing]"$r
    end
    set svc_state (systemctl is-active lemond.service 2>/dev/null)
    if test "$svc_state" = "active"
        echo "lemond.service: "$ok"active"$r
    else
        echo "lemond.service: "$err"[FIX_HERE: $svc_state]"$r
    end

    echo -e "\n"$h"=== SHARED LIBRARY SONAME SANITY (XRT / FLM / LLAMA / LEMONADE) ==="$r
    set targets \
        /opt/xilinx/xrt/lib/*.so \
        /opt/fastflowlm/bin/flm \
        /opt/fastflowlm/lib/*.so \
        /usr/local/bin/llama-cli \
        /usr/local/bin/llama-server \
        /usr/local/lib/libggml*.so \
        /opt/bin/lemond \
        /opt/lemonade/bin/lemond
    set existing_targets
    for t in $targets
        if test -e "$t"
            set -a existing_targets "$t"
        end
    end
    set broken (ldd $existing_targets 2>/dev/null | grep "not found")
    if test -z "$broken"
        echo "All XRT, FLM, llama.cpp & Lemonade shared library links are clean"
    else
        echo $err"[FIX_HERE: broken .so links detected]"$r
        printf "%s\n" $broken
    end

    echo -e "\n"$h"=== SDK & COMPILER ENV (PARITY CHECK) ==="$r
    set checked
    for item in \
        "ROCM_PATH:/opt/rocm" \
        "HIP_PATH:/opt/rocm" \
        "XILINX_XRT:/opt/xilinx/xrt" \
        "BOOST_ROOT:/usr (unset)" \
        "BOOST_INCLUDEDIR:/usr/include (unset)" \
        "BOOST_LIBRARYDIR:/usr/lib (unset)" \
        "Protobuf_DIR:/usr/lib/cmake/protobuf (unset)" \
        "VULKAN_SDK:/usr (unset)" \
        "VK_DRIVER_FILES:system ICDs (unset)" \
        "AMD_VULKAN_ICD:RADV default (unset)" \
        "MODULAR_HOME:~/.modular or ~/.cache/modular (unset)" \
        "MOJO_PYTHON_LIBRARY:auto-detected libpython (unset)" \
        "HSA_OVERRIDE_GFX_VERSION:native gfx (unset)" \
        "GPU_MAX_HEAP_SIZE:100% pool (unset)" \
        "LEMONADE_CACHE_DIR:~/.cache/lemonade (unset)" \
        "CC:system cc (unset)" \
        "CXX:system c++ (unset)"
        set kv (string split -m1 ":" $item)
        set -a checked $kv[1]
        if set -q $kv[1]
            if test "$$kv[1]" = "$kv[2]"
                printf "%-25s = %s [SET (default)]\n" $kv[1] "$$kv[1]"
            else
                printf "%-25s = %s %s[OVERRIDE | def: %s]%s\n" $kv[1] "$$kv[1]" $warn $kv[2] $r
            end
        else
            printf "%-25s = (unset) -> def: %s\n" $kv[1] $kv[2]
        end
    end

    echo -e "\n"$h"=== LINKER & INCLUDE PATHS ==="$r
    for pvar in PATH LD_LIBRARY_PATH LIBRARY_PATH CPATH CMAKE_PREFIX_PATH PKG_CONFIG_PATH PYTHONPATH
        if set -q $pvar
            echo $warn"$pvar"$r" = "(string join ":" $$pvar)
        else
            echo "$pvar = (unset)"
        end
    end

    echo -e "\n"$h"=== OTHER ACTIVE SDK VARS ==="$r
    set pat (string join "|" $checked)
    env | grep --color=never -E "^(HSA_|ROCR_|ROCM_|HIP_|GGML_|XRT_|XILINX_|BOOST_|Protobuf_|LEMONADE_|HRX_|LOOM_|AMD_|MODULAR_|MOJO_|MAX_|VULKAN_|VK_|PIXI_|CONDA_)" | grep --color=never -vE "^($pat)=" || echo "None"
end

