# PackageManager Module - Unified package management abstraction

function Get-InstalledPackages {
    <#
    .SYNOPSIS
        获取已安装包的列表。

    .DESCRIPTION
        根据指定的包管理器类型返回已安装包的名称列表。
        内部辅助函数，供 Install-Packages 使用。

    .PARAMETER PackageManager
        包管理器类型：'scoop'、'uv'、'vscode' 或 'winget'。

    .OUTPUTS
        String[]. 已安装包的名称数组。
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateSet('scoop', 'uv', 'vscode', 'winget')]
        [string]$PackageManager
    )

    # 原因同 Invoke-PackageInstall：5.1 下调用方的 Stop 会让列表命令的 stderr 提示变成异常，列表就成了空的
    $ErrorActionPreference = 'Continue'
    try {
        switch ($PackageManager) {
            'scoop' {
                $result = scoop list 6>$null
                if ($result) {
                    return $result.Name
                }
                return @()
            }
            'uv' {
                # uv tool list 每个工具一行 "<name> v<version>"，其下以 "- " 开头的行是可执行文件
                $result = uv tool list 2>$null |
                    Where-Object { $_ -and $_ -notmatch '^\s*-' } |
                    ForEach-Object { ($_ -split '\s+')[0] }
                if ($result) {
                    return $result
                }
                return @()
            }
            'vscode' {
                $result = code --list-extensions 2>$null
                if ($result) {
                    return $result
                }
                return @()
            }
            'winget' {
                # winget list 是表格输出：按两个以上空格分列，第二列是包 ID
                $result = winget list --accept-source-agreements 2>$null |
                    Select-Object -Skip 2 |
                    ForEach-Object { ($_ -split '\s{2,}')[1] } |
                    Where-Object { $_ }
                if ($result) {
                    return $result
                }
                return @()
            }
        }
    }
    catch {
        Write-Verbose "Failed to retrieve installed packages for $PackageManager`: $($_.Exception.Message)"
        return @()
    }
}

function Get-NormalizeFunction {
    <#
    .SYNOPSIS
        返回包名标准化函数（scriptblock）。

    .DESCRIPTION
        根据包管理器类型返回相应的包名标准化函数。
        uv 工具名按 Python 包名处理：转小写并将下划线替换为连字符。

    .PARAMETER PackageManager
        包管理器类型：'scoop'、'uv'、'vscode' 或 'winget'。

    .OUTPUTS
        ScriptBlock. 接受字符串参数并返回标准化后的包名。
    #>
    [CmdletBinding()]
    [OutputType([scriptblock])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateSet('scoop', 'uv', 'vscode', 'winget')]
        [string]$PackageManager
    )

    switch ($PackageManager) {
        'winget' {
            # winget 包 ID 不区分大小写
            return { param($name) $name.ToLower() }
        }
        'uv' {
            # Python 包名标准化：小写 + 连字符替代下划线
            return { param($name) $name.ToLower() -replace '[-_]', '-' }
        }
        default {
            # scoop 和 vscode 不需要特殊标准化
            return { param($name) $name }
        }
    }
}

function Invoke-PackageInstall {
    <#
    .SYNOPSIS
        执行实际的包安装命令。

    .DESCRIPTION
        根据包管理器类型和选项执行相应的安装命令。
        内部辅助函数，供 Install-Packages 使用。

    .PARAMETER PackageManager
        包管理器类型：'scoop'、'uv'、'vscode' 或 'winget'。

    .PARAMETER PackageName
        要安装的包名称。

    .PARAMETER GlobalInstall
        (仅 scoop) 是否全局安装。

    .PARAMETER ExtraArgs
        追加到安装命令末尾的参数，例如 uv 的 '--with', 'beanquery'。

    .OUTPUTS
        PSCustomObject. Success (bool) 表示安装是否成功；
        Message (string) 是失败时输出的最后一个非空行，用来说明原因。
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateSet('scoop', 'uv', 'vscode', 'winget')]
        [string]$PackageManager,

        [Parameter(Mandatory = $true)]
        [string]$PackageName,

        [Parameter()]
        [switch]$GlobalInstall,

        [Parameter()]
        [string[]]$ExtraArgs = @()
    )

    # Windows PowerShell 5.1 在调用方设了 ErrorActionPreference=Stop 时，2>&1 会把原生命令的任意 stderr 行当作
    # 终止错误抛出，而 uv 成功时也把进度写到 stderr。这里只按退出码判断成败。
    $ErrorActionPreference = 'Continue'
    # scoop 是 PowerShell 脚本，不一定设置退出码，所以先清掉上一个命令留下的值
    $global:LASTEXITCODE = 0
    try {
        $output = switch ($PackageManager) {
            'scoop' {
                if ($GlobalInstall) {
                    gsudo scoop install -g $PackageName @ExtraArgs 2>&1
                }
                else {
                    scoop install $PackageName @ExtraArgs 2>&1
                }
            }
            'uv' {
                uv tool install $PackageName @ExtraArgs 2>&1
            }
            'vscode' {
                code --install-extension $PackageName @ExtraArgs 2>&1
            }
            'winget' {
                winget install --id $PackageName --exact --source winget --silent --accept-package-agreements --accept-source-agreements --disable-interactivity @ExtraArgs 2>&1
            }
        }

        $success = if ($PackageManager -eq 'winget') {
            # 已安装或已是最新时 winget 也返回非零错误码，这两类不算失败
            $LASTEXITCODE -eq 0 -or $LASTEXITCODE -in @(-1978335189, -1978335135)
        } else {
            $LASTEXITCODE -eq 0
        }
        $lastLine = @($output | ForEach-Object { "$_".Trim() } | Where-Object { $_ }) | Select-Object -Last 1
        $message = if ($success) { '' } elseif ($lastLine) { $lastLine } else { "exit code $LASTEXITCODE" }
        return [PSCustomObject]@{ Success = $success; Message = $message }
    }
    catch {
        return [PSCustomObject]@{ Success = $false; Message = $_.Exception.Message }
    }
}

function Install-Packages {
    <#
    .SYNOPSIS
        统一的包管理器安装接口，支持 scoop、uv 工具、VSCode 扩展和 WinGet。

    .DESCRIPTION
        Install-Packages 提供统一的包安装抽象，支持四种包管理器：
        - scoop: Windows 包管理器，支持全局安装（-GlobalInstall）
        - uv: Python 命令行工具（uv tool install，每个工具独立环境），自动标准化包名（小写 + 连字符）
        - vscode: Visual Studio Code 扩展管理器
        - winget: Windows 官方包管理器（来自 winget 源，静默安装）

        功能特性：
        - 自动检测并跳过已安装的包
        - 彩色输出：已安装=灰色，安装中=绿色，成功=绿色，失败=红色
        - 返回详细的安装摘要（总数、成功、失败、跳过）
        - 安装失败时打印命令输出的最后一行，说明失败原因
        - 支持 -WhatIf（预览模式）和 -Verbose（详细日志）
        - 错误处理：包管理器不可用时提前报错

    .PARAMETER PackageManager
        包管理器类型，可选值：'scoop'、'uv'、'vscode'、'winget'。

    .PARAMETER Packages
        要安装的包名称数组（字符串数组）。

    .PARAMETER GlobalInstall
        (仅 scoop 有效) 是否全局安装包（需要管理员权限）。

    .PARAMETER ExtraArgs
        按包名追加安装参数的哈希表，例如 @{ 'fava' = @('--with', 'beanquery') }。

    .EXAMPLE
        Install-Packages -PackageManager 'scoop' -Packages @('git', 'nodejs', 'python')

        安装 scoop 包到用户目录（默认）。

    .EXAMPLE
        Install-Packages -PackageManager 'scoop' -Packages @('vcredist2022') -GlobalInstall

        全局安装 scoop 包（通常用于系统级依赖）。

    .EXAMPLE
        Install-Packages -PackageManager 'uv' -Packages @('git-fame', 'fava') -ExtraArgs @{ 'fava' = @('--with', 'beanquery') }

        用 uv tool install 安装 Python 命令行工具，fava 的环境里额外装上 beanquery。包名会自动标准化（例如：Git_Fame → git-fame）。

    .EXAMPLE
        Install-Packages -PackageManager 'vscode' -Packages @('ms-python.python', 'esbenp.prettier-vscode')

        安装 VSCode 扩展。

    .EXAMPLE
        Install-Packages -PackageManager 'scoop' -Packages @('git', 'nodejs') -WhatIf

        预览安装操作，但不实际执行（仅显示将要安装的包）。

    .OUTPUTS
        PSCustomObject. 包含以下字段的安装摘要：
        - PackageManager (string): 使用的包管理器
        - Total (int): 请求安装的包总数
        - Installed (int): 成功安装的包数量
        - Failed (int): 安装失败的包数量
        - Skipped (int): 跳过的包数量（已安装或 WhatIf）

    .NOTES
        - 要求对应的包管理器命令（scoop/uv/code/winget）在系统 PATH 中可用
        - uv 工具名会自动标准化：转小写并将下划线/连字符统一为连字符
        - scoop 全局安装（-GlobalInstall）通常需要管理员权限
        - 已安装的包会自动跳过，不会重复安装
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([PSCustomObject])]
    param (
        [Parameter(Mandatory = $true, Position = 0)]
        [ValidateSet('scoop', 'uv', 'vscode', 'winget')]
        [string]$PackageManager,

        [Parameter(Mandatory = $true, Position = 1)]
        [string[]]$Packages,

        [Parameter()]
        [switch]$GlobalInstall,

        [Parameter()]
        [string]$Label,

        [Parameter()]
        [hashtable]$ExtraArgs = @{}
    )

    # 验证包管理器是否可用
    $managerCommand = switch ($PackageManager) {
        'scoop' { 'scoop' }
        'uv' { 'uv' }
        'vscode' { 'code' }
        'winget' { 'winget' }
    }

    if (-not (Get-Command $managerCommand -ErrorAction SilentlyContinue)) {
        throw "$PackageManager is not available. Please install $managerCommand first."
    }

    # 初始化摘要对象
    $summary = [PSCustomObject]@{
        PackageManager = $PackageManager
        Total          = $Packages.Count
        Installed      = 0
        Failed         = 0
        Skipped        = 0
    }

    # 获取已安装包列表
    Write-Verbose "Retrieving installed packages for $PackageManager..."
    $installedPackages = Get-InstalledPackages -PackageManager $PackageManager
    $normalizeFunc = Get-NormalizeFunction -PackageManager $PackageManager

    # 标准化已安装包列表（用于比较）
    $normalizedInstalled = $installedPackages | ForEach-Object { & $normalizeFunc $_ }

    $header = if ($Label) { "$Label ($($Packages.Count) packages)" } else { "Installing $($Packages.Count) package(s) using $PackageManager" }
    Write-Host "`n$header" -ForegroundColor Cyan
    if ($GlobalInstall -and $PackageManager -eq 'scoop') {
        Write-Host "(Global installation enabled)" -ForegroundColor Yellow
    }

    foreach ($package in $Packages) {
        # 检查是否已安装（标准化后比较）
        $normalizedPackage = & $normalizeFunc $package
        $isInstalled = $normalizedPackage -in $normalizedInstalled

        if ($isInstalled) {
            $summary.Skipped++
            Write-Host "  $package" -NoNewline -ForegroundColor DarkGray
            Write-Host " (already installed)" -ForegroundColor DarkGray
        }
        elseif ($PSCmdlet.ShouldProcess($package, "Install using $PackageManager")) {
            Write-Host "  Installing $package..." -NoNewline -ForegroundColor Green

            $installParams = @{
                PackageManager = $PackageManager
                PackageName    = $package
            }
            if ($GlobalInstall) {
                $installParams['GlobalInstall'] = $true
            }
            if ($ExtraArgs.ContainsKey($package)) {
                $installParams['ExtraArgs'] = $ExtraArgs[$package]
            }

            $result = Invoke-PackageInstall @installParams

            if ($result.Success) {
                $summary.Installed++
                Write-Host " OK" -ForegroundColor Green
            }
            else {
                $summary.Failed++
                Write-Host " FAILED" -ForegroundColor Red
                Write-Host "    $($result.Message)" -ForegroundColor DarkGray
            }
        }
        else {
            # WhatIf mode
            $summary.Skipped++
            Write-Host "  Would install: $package" -ForegroundColor Yellow
        }
    }

    # 输出摘要
    Write-Host "`n=== Installation Summary ===" -ForegroundColor Cyan
    Write-Host "Package Manager: $PackageManager" -ForegroundColor White
    Write-Host "Total: $($summary.Total)" -ForegroundColor White
    Write-Host "Installed: $($summary.Installed)" -ForegroundColor Green
    if ($summary.Failed -gt 0) {
        Write-Host "Failed: $($summary.Failed)" -ForegroundColor Red
    }
    Write-Host "Skipped: $($summary.Skipped)" -ForegroundColor Yellow

    return $summary
}

# 导出公共函数
Export-ModuleMember -Function Install-Packages
