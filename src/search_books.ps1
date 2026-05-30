param()

$books = @("معاني القرآن", "المحتسب", "التمهيد للباقلاني", "الفصل في الملل", "المنقذ من الضلال", "الحيوان للجاحظ", "مفتاح دار السعادة", "النبوات", "تلبيس إبليس", "درء تعارض العقل", "العقائد النسفية", "تهافت الفلاسفة")

foreach ($b in $books) {
    Write-Host "=== $b ==="
    $res = & "D:\06. Antigravity\golden-shamela-mcp\src\query.ps1" -Action SearchBooks -Query $b -Limit 5
    Write-Host $res
    Write-Host ""
}
