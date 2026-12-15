# Copy-VMCustomAttributes

![PowerShell](https://img.shields.io/badge/PowerShell-5.1%20%7C%207.x-5391FE?logo=powershell&logoColor=white)
![PowerCLI](https://img.shields.io/badge/VMware-PowerCLI-607078?logo=vmware&logoColor=white)
![vSphere](https://img.shields.io/badge/vSphere-vCenter-1d428a)

Copy vCenter **Custom Attributes** (annotations) from one VM to one or more other VMs – safely, with dry-run support, filtering and cross-vCenter handling.

Typical use cases:

- **VM rebuilds / replacements** – a new VM replaces an old one and should inherit owner, cost center, application, contact, etc.
- **Cross-vCenter migrations** – attributes are not always carried over when VMs move between vCenter instances.
- **Standardisation** – use a "template" VM as reference and roll its attributes out to a group of VMs.

---

## ✨ Features

| | |
|---|---|
| 🔁 **One-to-many** | Copy from one source VM to any number of target VMs in a single run |
| 🛡️ **Safe by default** | Existing values on the target are kept unless `-Overwrite` is set; empty source values are skipped |
| 🧪 **Dry run** | Full `-WhatIf` / `-Confirm` support – see exactly what would change before it changes |
| 🎯 **Filtering** | `-Include` / `-Exclude` with wildcards, e.g. to skip attributes written by backup tools |
| 🌐 **Cross-vCenter** | Source and target can live on different vCenters; attributes are matched by name, missing definitions can be created with `-CreateMissing` |
| 📋 **Reporting** | Result table with old/new value and status per attribute, plus optional CSV export |

---

## 📦 Requirements

- Windows PowerShell 5.1 or PowerShell 7.x
- [VMware PowerCLI](https://developer.broadcom.com/powercli) (`VMware.VimAutomation.Core`)
- vCenter permissions to read and set custom attributes (`Global.Set custom attribute`), and to manage them (`Global.Manage custom attributes`) when using `-CreateMissing`

---

## 🚀 Quick start

```powershell
# 1. Dry run – shows what would be changed, changes nothing
.\Copy-VMCustomAttributes.ps1 -Server vcenter01.domain.local -SourceVM VM-OLD01 -TargetVM VM-NEW01 -WhatIf

# 2. Apply
.\Copy-VMCustomAttributes.ps1 -Server vcenter01.domain.local -SourceVM VM-OLD01 -TargetVM VM-NEW01
```

If you are already connected via `Connect-VIServer`, `-Server` can be omitted.

---

## 📖 Examples

**Multiple targets, overwrite existing values, skip backup attributes**

```powershell
.\Copy-VMCustomAttributes.ps1 -SourceVM VM-OLD01 -TargetVM VM-NEW01,VM-NEW02 `
    -Overwrite -Exclude 'Last Backup','NB_*'
```

**Only copy selected attributes**

```powershell
.\Copy-VMCustomAttributes.ps1 -SourceVM VM-TEMPLATE -TargetVM (Get-Cluster 'Cluster01' | Get-VM) `
    -Include 'Owner','CostCenter','Application*'
```

**Source and target on different vCenters**

```powershell
.\Copy-VMCustomAttributes.ps1 -Server vc-old.domain.local,vc-new.domain.local `
    -SourceVM VM01 -TargetVM VM01 -CreateMissing
```

**VM name exists on more than one vCenter – pass the VM objects**

```powershell
.\Copy-VMCustomAttributes.ps1 `
    -SourceVM (Get-VM VM01 -Server vc-old.domain.local) `
    -TargetVM (Get-VM VM01 -Server vc-new.domain.local)
```

**Export the result**

```powershell
.\Copy-VMCustomAttributes.ps1 -SourceVM VM-OLD01 -TargetVM VM-NEW01 -CsvPath .\attribute-copy.csv
```

---

## ⚙️ Parameters

| Parameter | Type | Description |
|---|---|---|
| `-SourceVM` | name / VM object | **Required.** VM to read the attributes from |
| `-TargetVM` | name(s) / VM object(s) | **Required.** VM(s) to write the attributes to |
| `-Server` | string[] | vCenter(s) to connect to. Optional if already connected |
| `-Include` | string[] | Only copy matching attributes (wildcards). Default: `*` |
| `-Exclude` | string[] | Skip matching attributes (wildcards) |
| `-Overwrite` | switch | Overwrite target values that are already set and differ |
| `-IncludeEmpty` | switch | Also copy empty source values (combine with `-Overwrite` to clear target values) |
| `-CreateMissing` | switch | Create attribute definitions missing on the target vCenter (same name and target type) |
| `-CsvPath` | string | Export the result to CSV (`;`-delimited, UTF-8) |
| `-WhatIf` / `-Confirm` | switch | Standard PowerShell safety switches |

---

## 📊 Output

For every target VM and attribute the script reports one of these statuses:

| Status | Meaning |
|---|---|
| `Gesetzt` | Value was written |
| `Unverändert (gleicher Wert)` | Target already has the same value |
| `Übersprungen: Ziel hat bereits Wert (-Overwrite)` | Target has a different value and `-Overwrite` was not set |
| `Übersprungen: Attribut fehlt auf Ziel-vCenter (-CreateMissing)` | Attribute does not exist on the target vCenter |
| `WhatIf` | Would have been written (dry run) |
| `FEHLER: …` | Write failed – the error message is included |

A summary grouped by status is printed at the end.

---

## 🔍 How it works

1. Connects to the given vCenter(s) (or uses existing connections).
2. Resolves the source VM and reads its annotations via `Get-Annotation` (VM-specific **and** global attributes).
3. Applies the `-Include` / `-Exclude` filters and drops empty values (unless `-IncludeEmpty`).
4. For each target VM:
   - determines which vCenter it belongs to,
   - looks up the attribute definition **by name** on that vCenter (creates it with `-CreateMissing`),
   - compares old and new value and writes with `Set-Annotation` only where needed.

---

## 📝 Notes

- Script messages and status values are in German.
- The script file is saved as **UTF-8 with BOM** so Windows PowerShell 5.1 parses umlauts correctly. Keep this encoding when editing – some editors drop the BOM on save.
- Always start with `-WhatIf` in production environments.
