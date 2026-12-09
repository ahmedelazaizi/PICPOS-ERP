# permissions_report.ps1 — تقرير صلاحيات للقراءة فقط (من يملك منحاً مشروطاً وما صلاحيات المستخدمين والمندوبين).
#
#   & D:\qa\tools\flutter_serial.ps1 powershell -NoProfile -File tool\owner_db\permissions_report.ps1 `
#        -DbFile D:\qa\owner_db_copy\<stamp>\work\picpos_unified.db [-OutDir D:\qa\owner_reports\<تاريخ>] [-Force]
#
# المسار نفسه الذي تعمل به tool\owner_db\measure_baseline.dart و inspect_readonly.dart (انظر with_sqlcipher.ps1):
#  * القاعدة نسخة عمل تحت D:\qa\ (ترفض الأداة غير ذلك ومجلد original\)؛ تُنسخ إلى مجلد مؤقت شقيق وتُفتح query_only
#    ثم يُحذف المؤقت. لا كتابة في القاعدة ولا في مجلد البيانات.
#  * المفتاح من QA_SQLCIPHER_KEY (raw:<64 hex> أو recovery:<رمز> أو pass:<عبارة>). إن لم يكن مضبوطاً يُطلب إدخاله
#    مخفياً ويبقى في هذه الجلسة فقط؛ لا يُطبع ولا يُكتب.
#  * المخرجات: permissions_report.md و permissions_report.csv في -OutDir (الافتراضي D:\qa\owner_reports\<yyyy-MM-dd>).
#  * آخر سطر: أعداد فقط دون أي اسم مستخدم.
param(
    [Parameter(Mandatory = $true)][string]$DbFile,
    [string]$OutDir = ('D:\qa\owner_reports\' + (Get-Date -Format 'yyyy-MM-dd')),
    [switch]$Force
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
Set-Location $root

if (-not (Test-Path -LiteralPath $DbFile)) { throw "DbFile not found: $DbFile" }
if (-not $env:QA_SQLCIPHER_KEY) {
    $sec = Read-Host -Prompt 'QA_SQLCIPHER_KEY (raw:<hex> | recovery:<code> | pass:<text>)' -AsSecureString
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
    try { $env:QA_SQLCIPHER_KEY = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr) }
    finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
    if (-not $env:QA_SQLCIPHER_KEY) { throw 'QA_SQLCIPHER_KEY is required (no key, no open).' }
}

# صيغة --name=value عمداً: PowerShell يفسّر `--db` المنفردة كاختصار -Debug ويُسقطها.
$dartArgs = @('run', 'tool/owner_db/permissions_report.dart', "--db=$DbFile", "--out-dir=$OutDir")
if ($Force) { $dartArgs += '--force' }
$withCipher = Join-Path $root 'tool\qa\with_sqlcipher.ps1'
& powershell -NoProfile -File $withCipher dart @dartArgs
exit $LASTEXITCODE
