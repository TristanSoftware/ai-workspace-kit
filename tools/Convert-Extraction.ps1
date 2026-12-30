# Normalizers for native tool exports. No source-code parsing or LLM calls.
function Get-DocfxIds($References) {
    foreach ($reference in $References) {
        if ($reference -is [string]) { $reference }
        elseif ($reference.uid) { $reference.uid }
        else { throw 'DocFX reference lacks a uid.' }
    }
}

function Convert-Compodoc([string]$Path, [string]$Project) {
    $model = Read-JsonFile $Path
    $symbols = [Collections.Generic.List[object]]::new()
    $references = [Collections.Generic.List[object]]::new()
    $recognized = 0
    foreach ($kind in @('components','injectables','directives','pipes','classes','interfaces','modules')) {
        if ($null -ne $model.PSObject.Properties[$kind]) { $recognized++ }
        foreach ($item in @(Get-Field $model $kind @())) {
            $name = Get-Field $item 'name' ''
            $file = Get-Field $item 'file' ''
            $uid = "${file}::$name"
            $symbols.Add([pscustomobject]@{project=$Project;uid=$uid;kind=$kind;source=$file;name=$name})
            foreach ($relation in @('imports','exports','providers','declarations','implements','extends')) {
                foreach ($target in @(Get-Field $item $relation @())) {
                    $targetName = if ($target -is [string]) { $target } else { Get-Field $target 'name' '' }
                    if ($targetName) { $references.Add([pscustomobject]@{project=$Project;source=$uid;target=$targetName;kind=$relation}) }
                }
            }
        }
    }
    if (-not $recognized) { throw 'Unrecognized Compodoc JSON format.' }
    return @{symbols=$symbols.ToArray();references=$references.ToArray()}
}
function Convert-Doxygen([string]$Directory, [string]$Project) {
    $index = Read-SafeXml (Join-Path $Directory 'index.xml')
    $symbols = [Collections.Generic.List[object]]::new()
    $references = [Collections.Generic.List[object]]::new()
    foreach ($compound in $index.SelectNodes('/doxygenindex/compound')) {
        $id = $compound.GetAttribute('refid')
        $file = Resolve-LocalPath $Directory ($id + '.xml')
        $document = Read-SafeXml $file
        foreach ($definition in $document.SelectNodes('/doxygen/compounddef')) {
            $location = $definition.SelectSingleNode('location')
            $source = if ($location) { $location.GetAttribute('file') } else { '' }
            $symbols.Add([pscustomobject]@{project=$Project;uid=$id;kind=$definition.GetAttribute('kind');name=$definition.SelectSingleNode('compoundname').InnerText;source=$source;line=$(if ($location) { $location.GetAttribute('line') } else { '' })})
            foreach ($base in $definition.SelectNodes('basecompoundref')) {
                $references.Add([pscustomobject]@{project=$Project;source=$id;target=$base.InnerText;kind='inherits'})
            }
            foreach ($include in $definition.SelectNodes('includes')) {
                $references.Add([pscustomobject]@{project=$Project;source=$id;target=$include.InnerText;kind='includes'})
            }
            foreach ($member in $definition.SelectNodes('sectiondef/memberdef')) {
                $memberId = $member.GetAttribute('id')
                $memberLocation = $member.SelectSingleNode('location')
                $symbols.Add([pscustomobject]@{project=$Project;uid=$memberId;kind=$member.GetAttribute('kind');name=$member.SelectSingleNode('name').InnerText;source=$(if ($memberLocation) { $memberLocation.GetAttribute('file') } else { $source });line=$(if ($memberLocation) { $memberLocation.GetAttribute('line') } else { '' })})
                foreach ($reference in $member.SelectNodes('references')) {
                    $references.Add([pscustomobject]@{project=$Project;source=$memberId;target=$reference.GetAttribute('refid');kind='references'})
                }
            }
        }
    }
    return @{symbols=@($symbols | Sort-Object uid -Unique);references=@($references | Sort-Object source,target,kind -Unique)}
}
