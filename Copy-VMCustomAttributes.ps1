<#
.SYNOPSIS
    Übernimmt Custom Attributes (Annotations) von einer Quell-VM auf eine oder mehrere Ziel-VMs.

.DESCRIPTION
    Liest alle Custom Attributes (TargetType VirtualMachine + Global) der Quell-VM und schreibt
    die Werte auf die Ziel-VM(s).
    - Standardmäßig werden leere Quellwerte übersprungen (-IncludeEmpty ändert das).
    - Standardmäßig werden auf dem Ziel bereits gesetzte, abweichende Werte NICHT überschrieben (-Overwrite).
    - Mit -Include / -Exclude lassen sich Attribute per Wildcard filtern (z.B. Backup-Attribute ausschließen).
    - Liegt die Ziel-VM auf einem anderen vCenter, wird das Attribut dort per Name gesucht;
      mit -CreateMissing wird es angelegt, falls es dort fehlt.
    - Unterstützt -WhatIf / -Confirm.

.PARAMETER SourceVM
    Name der Quell-VM (oder VM-Objekt).

.PARAMETER TargetVM
    Name(n) der Ziel-VM(s) (oder VM-Objekte).

.PARAMETER Server
    vCenter-Server (FQDN). Optional, wenn bereits per Connect-VIServer verbunden.
    Mehrere möglich, falls Quelle und Ziel auf unterschiedlichen vCentern liegen.

.PARAMETER Include
    Nur diese Attribute übernehmen (Wildcards erlaubt). Default: alle.

.PARAMETER Exclude
    Diese Attribute nicht übernehmen (Wildcards erlaubt).

.PARAMETER Overwrite
    Bereits gesetzte, abweichende Werte auf dem Ziel überschreiben.

.PARAMETER IncludeEmpty
    Auch leere Quellwerte übernehmen (leert dann ggf. das Ziel-Attribut, nur zusammen mit -Overwrite).

.PARAMETER CreateMissing
    Fehlende Attribut-Definitionen auf dem Ziel-vCenter anlegen (gleicher Name und TargetType).

.PARAMETER CsvPath
    Optional: Ergebnis zusätzlich als CSV exportieren.

.EXAMPLE
    .\Copy-VMCustomAttributes.ps1 -Server vcenter01.domain.local -SourceVM VM-ALT01 -TargetVM VM-NEU01 -WhatIf

.EXAMPLE
    .\Copy-VMCustomAttributes.ps1 -SourceVM VM-ALT01 -TargetVM VM-NEU01,VM-NEU02 -Overwrite -Exclude 'Last Backup','NB_*'

.EXAMPLE
    # Quelle und Ziel auf unterschiedlichen vCentern
    .\Copy-VMCustomAttributes.ps1 -Server vc-alt.domain.local,vc-neu.domain.local -SourceVM VM01 -TargetVM VM01 -CreateMissing
#>
[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
param(
    [Parameter(Mandatory = $true)]
    [object]$SourceVM,

    [Parameter(Mandatory = $true)]
    [object[]]$TargetVM,

    [string[]]$Server,

    [string[]]$Include = @('*'),

    [string[]]$Exclude = @(),

    [switch]$Overwrite,

    [switch]$IncludeEmpty,

    [switch]$CreateMissing,

    [string]$CsvPath
)

#region Helper
function Test-NameMatch {
    param([string]$Name, [string[]]$Patterns)
    foreach ($p in $Patterns) { if ($Name -like $p) { return $true } }
    return $false
}

function Get-VIServerOfEntity {
    # Ermittelt die VIServer-Verbindung, zu der ein Inventory-Objekt gehört
    param($Entity)
    $entityHost = ([uri]$Entity.ExtensionData.Client.ServiceUrl).Host
    $global:DefaultVIServers | Where-Object { $_.ServiceUri.Host -eq $entityHost -and $_.IsConnected } | Select-Object -First 1
}

function Resolve-VM {
    param($Vm, [string]$Role)
    if ($Vm -is [VMware.VimAutomation.ViCore.Types.V1.Inventory.VirtualMachine]) { return ,$Vm }
    $found = @(Get-VM -Name $Vm -ErrorAction SilentlyContinue)
    if ($found.Count -eq 0) { throw "$Role-VM '$Vm' wurde nicht gefunden." }
    if ($found.Count -gt 1) {
        $where = ($found | ForEach-Object { "$($_.Name) @ $((Get-VIServerOfEntity $_).Name)" }) -join ', '
        throw "$Role-VM '$Vm' ist nicht eindeutig ($where). Bitte VM-Objekt übergeben."
    }
    return ,$found[0]
}
#endregion

#region Verbindung
if (-not (Get-Module -Name VMware.VimAutomation.Core)) {
    Import-Module VMware.VimAutomation.Core -ErrorAction Stop
}

if ($Server) {
    foreach ($s in $Server) {
        $already = $global:DefaultVIServers | Where-Object { $_.Name -eq $s -and $_.IsConnected }
        if (-not $already) {
            Write-Host "Verbinde mit $s ..." -ForegroundColor Cyan
            Connect-VIServer -Server $s -ErrorAction Stop | Out-Null
        }
    }
}
if (-not ($global:DefaultVIServers | Where-Object IsConnected)) {
    throw "Keine vCenter-Verbindung. Bitte -Server angeben oder vorher Connect-VIServer ausführen."
}
#endregion

#region Quelle lesen
$src       = Resolve-VM -Vm $SourceVM -Role 'Quell'
$srcServer = Get-VIServerOfEntity $src

$srcAnnotations = @(Get-Annotation -Entity $src -Server $srcServer |
    Where-Object { (Test-NameMatch $_.Name $Include) -and -not (Test-NameMatch $_.Name $Exclude) } |
    Where-Object { $IncludeEmpty -or -not [string]::IsNullOrEmpty($_.Value) })

if ($srcAnnotations.Count -eq 0) {
    Write-Warning "Quell-VM '$($src.Name)' hat keine (passenden, gefüllten) Custom Attributes."
    return
}

# TargetType der Quell-Attribute merken (für -CreateMissing)
$srcAttrDefs = @{}
Get-CustomAttribute -Server $srcServer -ErrorAction SilentlyContinue | Where-Object { -not $_.TargetType -or $_.TargetType -eq 'VirtualMachine' } |
    ForEach-Object { $srcAttrDefs[$_.Name] = $_ }

Write-Host ("Quelle: {0} @ {1} - {2} Attribut(e) zu übernehmen" -f $src.Name, $srcServer.Name, $srcAnnotations.Count) -ForegroundColor Cyan
#endregion

#region Ziel(e) schreiben
$results = New-Object System.Collections.Generic.List[object]

foreach ($t in $TargetVM) {
    try {
        $tgt = Resolve-VM -Vm $t -Role 'Ziel'
    } catch {
        Write-Warning $_.Exception.Message
        continue
    }
    if ($tgt.Id -eq $src.Id -and (Get-VIServerOfEntity $tgt).Name -eq $srcServer.Name) {
        Write-Warning "Ziel '$($tgt.Name)' ist identisch mit der Quelle - übersprungen."
        continue
    }

    $tgtServer = Get-VIServerOfEntity $tgt

    # Aktuelle Ziel-Werte
    $tgtValues = @{}
    Get-Annotation -Entity $tgt -Server $tgtServer | ForEach-Object { $tgtValues[$_.Name] = $_.Value }

    # Attribut-Definitionen auf dem Ziel-vCenter
    $tgtAttrDefs = @{}
    Get-CustomAttribute -Server $tgtServer -ErrorAction SilentlyContinue | Where-Object { -not $_.TargetType -or $_.TargetType -eq 'VirtualMachine' } |
        ForEach-Object { $tgtAttrDefs[$_.Name] = $_ }

    foreach ($a in $srcAnnotations) {
        $name     = $a.Name
        $newValue = [string]$a.Value
        $oldValue = if ($tgtValues.ContainsKey($name)) { [string]$tgtValues[$name] } else { $null }
        $status   = $null

        # Attribut-Definition auf Ziel sicherstellen
        $attr = $tgtAttrDefs[$name]
        if (-not $attr) {
            if ($CreateMissing) {
                $tt = if ($srcAttrDefs[$name]) { $srcAttrDefs[$name].TargetType } else { 'VirtualMachine' }
                if ($PSCmdlet.ShouldProcess("$($tgtServer.Name)", "Custom Attribute '$name' anlegen (TargetType: $(if ($tt) { $tt } else { 'Global' }))")) {
                    $attr = New-CustomAttribute -Name $name -TargetType $tt -Server $tgtServer -ErrorAction Stop
                    $tgtAttrDefs[$name] = $attr
                } else {
                    $status = 'WhatIf: Attribut würde angelegt'
                }
            } else {
                $status = 'Übersprungen: Attribut fehlt auf Ziel-vCenter (-CreateMissing)'
            }
        }

        if (-not $status) {
            if ($oldValue -eq $newValue) {
                $status = 'Unverändert (gleicher Wert)'
            } elseif (-not [string]::IsNullOrEmpty($oldValue) -and -not $Overwrite) {
                $status = 'Übersprungen: Ziel hat bereits Wert (-Overwrite)'
            } elseif ($PSCmdlet.ShouldProcess("$($tgt.Name)", "Set '$name' = '$newValue' (alt: '$oldValue')")) {
                try {
                    Set-Annotation -Entity $tgt -CustomAttribute $attr -Value $newValue -Server $tgtServer -Confirm:$false -ErrorAction Stop | Out-Null
                    $status = 'Gesetzt'
                } catch {
                    $status = "FEHLER: $($_.Exception.Message)"
                }
            } else {
                $status = 'WhatIf'
            }
        }

        $results.Add([pscustomobject]@{
            SourceVM  = $src.Name
            TargetVM  = $tgt.Name
            vCenter   = $tgtServer.Name
            Attribute = $name
            OldValue  = $oldValue
            NewValue  = $newValue
            Status    = $status
        })
    }
}
#endregion

#region Ausgabe
$results | Format-Table TargetVM, Attribute, OldValue, NewValue, Status -AutoSize -Wrap

$summary = $results | Group-Object Status | Select-Object @{n='Status';e={$_.Name}}, Count
$summary | Format-Table -AutoSize

if ($CsvPath) {
    $results | Export-Csv -Path $CsvPath -NoTypeInformation -Delimiter ';' -Encoding UTF8
    Write-Host "CSV exportiert: $CsvPath" -ForegroundColor Green
}
#endregion
