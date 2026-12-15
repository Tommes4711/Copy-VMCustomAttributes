# Copy-VMCustomAttributes

PowerCLI script that copies vCenter **custom attributes (annotations)** from a source VM to one or more target VMs – also across different vCenter servers.

## Features

- Copies all custom attributes of the source VM (TargetType `VirtualMachine` and `Global`)
- One or more target VMs per run
- Existing target values are **not** overwritten unless `-Overwrite` is set
- Empty source values are skipped unless `-IncludeEmpty` is set
- Filter attributes with wildcards via `-Include` / `-Exclude` (e.g. skip backup-tool attributes)
- Cross-vCenter: attributes are matched by name on the target vCenter; `-CreateMissing` creates missing definitions
- Full `-WhatIf` / `-Confirm` support
- Result table plus optional CSV export (`-CsvPath`, `;`-delimited)

## Requirements

- VMware PowerCLI (`VMware.VimAutomation.Core`)
- Windows PowerShell 5.1 or PowerShell 7
- Permission to read/set custom attributes (and to create them, for `-CreateMissing`)

## Usage

```powershell
# Dry run
.\Copy-VMCustomAttributes.ps1 -Server vcenter01.domain.local -SourceVM VM-OLD01 -TargetVM VM-NEW01 -WhatIf

# Multiple targets, overwrite existing values, skip backup attributes
.\Copy-VMCustomAttributes.ps1 -SourceVM VM-OLD01 -TargetVM VM-NEW01,VM-NEW02 -Overwrite -Exclude 'Last Backup','NB_*'

# Source and target on different vCenters
.\Copy-VMCustomAttributes.ps1 -Server vc-old.domain.local,vc-new.domain.local -SourceVM VM01 -TargetVM VM01 -CreateMissing

# Ambiguous VM name across vCenters: pass the VM object
.\Copy-VMCustomAttributes.ps1 -SourceVM (Get-VM VM01 -Server vc-old.domain.local) -TargetVM (Get-VM VM01 -Server vc-new.domain.local)
```

## Parameters

| Parameter | Description |
|---|---|
| `-SourceVM` | Source VM (name or object) |
| `-TargetVM` | Target VM(s) (names or objects) |
| `-Server` | vCenter server(s) to connect to (optional if already connected) |
| `-Include` | Only copy matching attributes (wildcards, default `*`) |
| `-Exclude` | Skip matching attributes (wildcards) |
| `-Overwrite` | Overwrite existing, different target values |
| `-IncludeEmpty` | Also copy empty source values |
| `-CreateMissing` | Create missing attribute definitions on the target vCenter |
| `-CsvPath` | Export results to CSV |

## Note

The script file is saved as **UTF-8 with BOM** so Windows PowerShell 5.1 parses it correctly. Keep that encoding when editing.
