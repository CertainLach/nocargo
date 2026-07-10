source $stdenv/setup
source $builderCommon
shopt -s nullglob

buildFlagsArray+=( -Cmetadata="$rustcMeta" )

configurePhase() {
    runHook preConfigure

    convertCargoToml

    libSrc="$(jq --raw-output '.lib.path // ""' "$cargoTomlJson")"
    if [[ -z "$libSrc" && -e src/lib.rs ]]; then
        libSrc=src/lib.rs
    fi
    if [[ ! -e "$libSrc" ]]; then
        echo "No library to be built"
        mkdir $out $dev
        exit 0
    fi

    crateName="$(jq --raw-output '.lib.name // (.package.name // "" | gsub("-"; "_"))' "$cargoTomlJson")"
    if [[ -z "$crateName" ]]; then
        echo "Package name must be set"
        exit 1
    fi

    if [[ -z "$edition" ]]; then
        edition="$(jq --raw-output '.package.edition // .lib.edition // ""' "$cargoTomlJson")"
    fi
    
    if [[ -n "$edition" ]]; then
        buildFlagsArray+=(--edition="$edition")
    fi

    mapfile -t crateTypes < <(jq --raw-output '.lib."crate-type" // ["lib"] | .[]' "$cargoTomlJson")
    procMacro="$(jq --raw-output 'if .lib."proc-macro" or .lib."proc_macro" then "1" else "" end' "$cargoTomlJson")"

    if [[ -n "$procMacro" ]]; then
        # Override crate type.
        crateTypes=("proc-macro")
        buildFlagsArray+=(--extern=proc_macro $buildFlagsIfProcMacro)
    else
        buildFlagsArray+=($buildFlagsIfNotProcMacro)
    fi

    needLinkDeps=
    buildCdylib=
    for crateType in "${crateTypes[@]}"; do
        case "$crateType" in
            lib|rlib)
                ;;
            dylib|staticlib|proc-macro|bin)
                needLinkDeps=1
                ;;
            cdylib)
                needLinkDeps=1
                buildCdylib=1
                ;;
            *)
                echo "Unsupported crate-type: $crateType"
                exit 1
                ;;
        esac
    done
    if [[ -n "$needLinkDeps" ]]; then
        addExternFlags buildFlagsArray link $dependencies
    else
        addExternFlags buildFlagsArray meta $dependencies
    fi

    declare -a cdylibBuildFlagsArray
    importBuildOut buildFlagsArray cdylibBuildFlagsArray "$buildDrv"
    # FIXME: cargo include cdylib flags for all crate-types once cdylib is included.
    buildFlagsArray+=( "${cdylibBuildFlagsArray[@]}" )

    addFeatures buildFlagsArray $features
    setCargoCommonBuildEnv
    export CARGO_CRATE_NAME="$crateName"

    collectTransDeps $dev/rust-support/deps-closure $dependencies
    buildFlagsArray+=(-Ldependency="$dev/rust-support/deps-closure")

    runHook postConfigure
}

buildPhase() {
    runHook preBuild

    local crateTypesCommaSep
    printf -v crateTypesCommaSep '%s,' "${crateTypes[@]}"
    crateTypesCommaSep="${crateTypesCommaSep%,}"

    mkdir -p $out/rlib
    runRustc "Building lib" \
        "$libSrc" \
        --out-dir="$out/rlib" \
        --crate-name="$crateName" \
        --crate-type="$crateTypesCommaSep" \
        --emit=metadata,link \
        -Cextra-filename="-$rustcMeta" \
        $buildFlags \
        "${buildFlagsArray[@]}"

    runHook postBuild
}

installPhase() {
    runHook preInstall

    mkdir -p $out $bin $dev/rlib $dev/rust-support/deps-closure

    if [[ -n "$procMacro" ]]; then
        touch $dev/rust-support/proc-macro
    fi

    local crateType
    for crateType in "${crateTypes[@]}"; do
        case "$crateType" in
            cdylib)
                mkdir -p $out/lib
                mv -t $out/lib $out/rlib/*"$sharedLibraryExt" 2>/dev/null || true
                ;;
            staticlib)
                mkdir -p $out/lib
                mv -t $out/lib $out/rlib/*.a 2>/dev/null || true
                ;;
        esac
    done

    # May be empty.
    mv -t $dev/rlib $out/rlib/*.rmeta 2>/dev/null || true
    ln -sft $dev/rust-support/deps-closure $out/rlib/* $dev/rlib/* 2>/dev/null || true

    runHook postInstall
}

genericBuild
