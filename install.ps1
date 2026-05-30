param(
    [Parameter(Position = 0)]
    [string]$Command = "compile"
)

$App = "tuple_space"
$Ebin = "ebin"

function Do-Compile {
    rebar3 compile
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    if (-not (Test-Path $Ebin)) { New-Item -ItemType Directory -Path $Ebin | Out-Null }
    Copy-Item -Force "_build\default\lib\$App\ebin\*" $Ebin
    Write-Host "OK: beam in ebin\"
}

function Do-Clean {
    rebar3 clean
    Remove-Item -Recurse -Force $Ebin, _build, Mnesia* -ErrorAction SilentlyContinue
    Remove-Item -Force erl_crash.dump -ErrorAction SilentlyContinue
}

switch ($Command) {
    "compile" { Do-Compile }
    "clean"   { Do-Clean }
    default {
        Write-Host "Uso: .\install.ps1 compile | clean"
        exit 1
    }
}
