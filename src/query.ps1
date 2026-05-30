param (
    [Parameter(Mandatory=$true)]
    [ValidateSet("SearchBooks", "ListCategories", "GetBook", "GetPage", "GetTOC", "SearchPages", "GetPageByNumber")]
    [string]$Action,
    
    [Parameter(Mandatory=$false)]
    [string]$Query,
    
    [Parameter(Mandatory=$false)]
    [int]$BookId,

    [Parameter(Mandatory=$false)]
    [int]$PageId,
    
    [Parameter(Mandatory=$false)]
    [string]$Category,

    [Parameter(Mandatory=$false)]
    [int]$Limit = 20,

    [Parameter(Mandatory=$false)]
    [int]$Volume,

    [Parameter(Mandatory=$false)]
    [int]$PageNumber
)

# -------------------------------------------------------------
# 1. Redirection to 32-bit PowerShell (for Jet OLEDB compatibility)
# -------------------------------------------------------------
$is32Bit = [IntPtr]::Size -eq 4
if (-not $is32Bit) {
    $sysWow64 = "C:\Windows\SysWOW64\WindowsPowerShell\v1.0\powershell.exe"
    if (-not (Test-Path $sysWow64)) {
        Write-Output "{ `"error`": `"SysWow64 PowerShell executable not found.`" }"
        exit 1
    }
    
    # Pack arguments for re-execution
    $argList = @("-ExecutionPolicy", "Bypass", "-File", $PSCommandPath, "-Action", $Action)
    if ($Query) { $argList += @("-Query", $Query) }
    if ($BookId) { $argList += @("-BookId", $BookId.ToString()) }
    if ($PageId) { $argList += @("-PageId", $PageId.ToString()) }
    if ($Category) { $argList += @("-Category", $Category) }
    if ($Limit) { $argList += @("-Limit", $Limit.ToString()) }
    if ($Volume) { $argList += @("-Volume", $Volume.ToString()) }
    if ($PageNumber) { $argList += @("-PageNumber", $PageNumber.ToString()) }
    
    $out = & $sysWow64 $argList
    Write-Output $out
    exit
}

# -------------------------------------------------------------
# 2. Configure 32-bit execution environment
# -------------------------------------------------------------
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$ErrorActionPreference = "Stop"

$goldRoot = $env:GOLDEN_SHAMELA_ROOT
if (-not $goldRoot) {
    $goldRoot = "D:\GoldenShamela_v2\golden shamela"
}

$filesDir = Join-Path $goldRoot "Files"
$booksDir = Join-Path $goldRoot "Books"
$mainMdb = Join-Path $filesDir "main.mdb"

if (-not (Test-Path $mainMdb)) {
    Write-Output "{ `"error`": `"Main database main.mdb not found at: $mainMdb`" }"
    exit 1
}

# Helper to open connection
function Open-Connection([string]$path) {
    $connStr = "Provider=Microsoft.Jet.OLEDB.4.0;Data Source=$path;"
    $conn = New-Object System.Data.OleDb.OleDbConnection($connStr)
    $conn.Open()
    return $conn
}

# Helper to locate book file path
function Get-BookPath([int]$bkid) {
    $folder = $bkid % 10
    $subDir = Join-Path $booksDir $folder.ToString()
    
    $p1 = Join-Path $subDir "$bkid.mdb"
    if (Test-Path $p1) { return $p1 }
    
    $p2 = Join-Path $subDir "$bkid.bok"
    if (Test-Path $p2) { return $p2 }
    
    return $null
}

# -------------------------------------------------------------
# 3. Process actions
# -------------------------------------------------------------
try {
    if ($Action -eq "SearchBooks") {
        $conn = Open-Connection $mainMdb
        $cmd = $conn.CreateCommand()
        
        $sql = "SELECT TOP $Limit b.bkid, b.bk, b.cat, b.auth, b.betaka, c.name as category_name FROM 0bok b LEFT JOIN 0cat c ON b.cat = c.id WHERE 1=1"
        
        if ($Query) {
            $escapedQuery = $Query -replace "'", "''"
            $sql += " AND (b.bk LIKE '%$escapedQuery%' OR b.auth LIKE '%$escapedQuery%')"
        }
        
        if ($Category) {
            $escapedCat = $Category -replace "'", "''"
            if ([int]::TryParse($Category, [ref]$catId)) {
                $sql += " AND b.cat = $catId"
            } else {
                $sql += " AND c.name LIKE '%$escapedCat%'"
            }
        }
        
        $cmd.CommandText = $sql
        $reader = $cmd.ExecuteReader()
        
        $results = @()
        while ($reader.Read()) {
            $results += @{
                book_id = [int]$reader["bkid"]
                book_name = $reader["bk"].ToString()
                category_id = [int]$reader["cat"]
                category_name = $reader["category_name"].ToString()
                author_name = $reader["auth"].ToString()
                betaka = $reader["betaka"].ToString()
            }
        }
        $conn.Close()
        Write-Output ($results | ConvertTo-Json -Depth 3 -Compress)
    }
    
    elseif ($Action -eq "ListCategories") {
        $conn = Open-Connection $mainMdb
        $cmd = $conn.CreateCommand()
        $cmd.CommandText = "SELECT id, name FROM 0cat ORDER BY catord"
        $reader = $cmd.ExecuteReader()
        
        $results = @()
        while ($reader.Read()) {
            $results += @{
                category_id = [int]$reader["id"]
                category_name = $reader["name"].ToString()
            }
        }
        $conn.Close()
        Write-Output ($results | ConvertTo-Json -Depth 2 -Compress)
    }
    
    elseif ($Action -eq "GetBook") {
        if (-not $BookId) { throw "BookId is required." }
        
        $conn = Open-Connection $mainMdb
        $cmd = $conn.CreateCommand()
        $cmd.CommandText = "SELECT b.*, c.name as category_name FROM 0bok b LEFT JOIN 0cat c ON b.cat = c.id WHERE b.bkid = $BookId"
        $reader = $cmd.ExecuteReader()
        
        $result = $null
        if ($reader.Read()) {
            $result = @{
                book_id = [int]$reader["bkid"]
                book_name = $reader["bk"].ToString()
                category_id = [int]$reader["cat"]
                category_name = $reader["category_name"].ToString()
                author_name = $reader["auth"].ToString()
                betaka = $reader["betaka"].ToString()
                author_info = $reader["AuthInf"].ToString()
            }
        }
        $conn.Close()
        
        if ($result) {
            Write-Output ($result | ConvertTo-Json -Depth 2 -Compress)
        } else {
            Write-Output "{ `"error`": `"Book ID $BookId not found.`" }"
        }
    }
    
    elseif ($Action -eq "GetPage") {
        if (-not $BookId -or -not $PageId) { throw "BookId and PageId are required." }
        
        $bookPath = Get-BookPath $BookId
        if (-not $bookPath) {
            Write-Output "{ `"error`": `"Book file for ID $BookId not found.`" }"
            exit
        }
        
        $conn = Open-Connection $bookPath
        $cmd = $conn.CreateCommand()
        $cmd.CommandText = "SELECT id, part, page, nass FROM book WHERE id = $PageId"
        $reader = $cmd.ExecuteReader()
        
        $result = $null
        if ($reader.Read()) {
            $result = @{
                page_id = [int]$reader["id"]
                volume = [int]$reader["part"]
                page_number = [int]$reader["page"]
                content = $reader["nass"].ToString()
            }
        }
        $conn.Close()
        
        if ($result) {
            Write-Output ($result | ConvertTo-Json -Depth 2 -Compress)
        } else {
            Write-Output "{ `"error`": `"Page ID $PageId not found in book $BookId.`" }"
        }
    }
    
    elseif ($Action -eq "GetPageByNumber") {
        if (-not $BookId -or -not $PageNumber) { throw "BookId and PageNumber are required." }
        
        $bookPath = Get-BookPath $BookId
        if (-not $bookPath) {
            Write-Output "{ `"error`": `"Book file for ID $BookId not found.`" }"
            exit
        }
        
        $conn = Open-Connection $bookPath
        $cmd = $conn.CreateCommand()
        
        $reader = $null
        if ($Volume) {
            try {
                $cmd.CommandText = "SELECT id, part, page, nass FROM book WHERE page = $PageNumber AND part = $Volume"
                $reader = $cmd.ExecuteReader()
            } catch {
                $cmd.CommandText = "SELECT id, part, page, nass FROM book WHERE page = $PageNumber AND part = '$Volume'"
                $reader = $cmd.ExecuteReader()
            }
        } else {
            $cmd.CommandText = "SELECT id, part, page, nass FROM book WHERE page = $PageNumber"
            $reader = $cmd.ExecuteReader()
        }
        
        $results = @()
        while ($reader.Read()) {
            $results += @{
                page_id = [int]$reader["id"]
                volume = [int]$reader["part"]
                page_number = [int]$reader["page"]
                content = $reader["nass"].ToString()
            }
        }
        $conn.Close()
        
        if ($results.Count -gt 0) {
            Write-Output ($results | ConvertTo-Json -Depth 3 -Compress)
        } else {
            Write-Output "{ `"error`": `"Page $PageNumber (Vol $Volume) not found in book $BookId.`" }"
        }
    }
    
    elseif ($Action -eq "GetTOC") {
        if (-not $BookId) { throw "BookId is required." }
        
        $bookPath = Get-BookPath $BookId
        if (-not $bookPath) {
            Write-Output "{ `"error`": `"Book file for ID $BookId not found.`" }"
            exit
        }
        
        $conn = Open-Connection $bookPath
        $cmd = $conn.CreateCommand()
        $cmd.CommandText = "SELECT TOP $Limit id, tit, lvl FROM title ORDER BY id"
        $reader = $cmd.ExecuteReader()
        
        $results = @()
        while ($reader.Read()) {
            $results += @{
                page_id = [int]$reader["id"]
                title = $reader["tit"].ToString()
                level = [int]$reader["lvl"]
            }
        }
        $conn.Close()
        Write-Output ($results | ConvertTo-Json -Depth 3 -Compress)
    }
    
    elseif ($Action -eq "SearchPages") {
        if (-not $BookId -or -not $Query) { throw "BookId and Query are required." }
        
        $bookPath = Get-BookPath $BookId
        if (-not $bookPath) {
            Write-Output "{ `"error`": `"Book file for ID $BookId not found.`" }"
            exit
        }
        
        $conn = Open-Connection $bookPath
        $cmd = $conn.CreateCommand()
        $escapedQuery = $Query -replace "'", "''"
        $cmd.CommandText = "SELECT TOP $Limit id, part, page, nass FROM book WHERE nass LIKE '%$escapedQuery%'"
        $reader = $cmd.ExecuteReader()
        
        $results = @()
        while ($reader.Read()) {
            $results += @{
                page_id = [int]$reader["id"]
                volume = [int]$reader["part"]
                page_number = [int]$reader["page"]
                content = $reader["nass"].ToString()
            }
        }
        $conn.Close()
        Write-Output ($results | ConvertTo-Json -Depth 3 -Compress)
    }
} catch {
    $err = $_.Exception.Message -replace "'", "''" -replace "`r`n", " " -replace "`n", " "
    Write-Output "{ `"error`": `"$err`" }"
}
