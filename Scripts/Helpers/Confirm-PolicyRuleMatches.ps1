function Confirm-PolicyRuleMatches {
    [CmdletBinding()]
    param(
        $Object1,
        $Object2
    )

    if (-not (Confirm-ObjectValueEqualityDeep $Object1 $Object2)) {
        return $false
    }

    $patterns1 = [System.Collections.Generic.List[string]]::new()
    $patterns2 = [System.Collections.Generic.List[string]]::new()
    Add-PolicyRuleMatchPatterns -Object $Object1 -Patterns $patterns1
    Add-PolicyRuleMatchPatterns -Object $Object2 -Patterns $patterns2

    if ($patterns1.Count -ne $patterns2.Count) {
        return $false
    }

    $patterns1.Sort([System.StringComparer]::Ordinal)
    $patterns2.Sort([System.StringComparer]::Ordinal)
    for ($i = 0; $i -lt $patterns1.Count; $i++) {
        if (-not [string]::Equals($patterns1[$i], $patterns2[$i], [System.StringComparison]::Ordinal)) {
            return $false
        }
    }

    return $true
}

function Add-PolicyRuleMatchPatterns {
    [CmdletBinding()]
    param(
        $Object,
        [System.Collections.Generic.List[string]] $Patterns
    )

    if ($null -eq $Object -or $Object -is [string]) {
        return
    }

    if ($Object -is [System.Collections.IDictionary]) {
        foreach ($key in $Object.Keys) {
            $value = $Object[$key]
            if ($key -ieq 'match' -or $key -ieq 'notMatch') {
                if ($value -is [string]) {
                    $Patterns.Add("$($key.ToLowerInvariant())`0$value")
                }
            }
            else {
                Add-PolicyRuleMatchPatterns -Object $value -Patterns $Patterns
            }
        }
    }
    elseif ($Object -is [System.Collections.IEnumerable]) {
        foreach ($item in $Object) {
            Add-PolicyRuleMatchPatterns -Object $item -Patterns $Patterns
        }
    }
    elseif ($Object -is [psobject]) {
        foreach ($property in $Object.PSObject.Properties) {
            if ($property.Name -ieq 'match' -or $property.Name -ieq 'notMatch') {
                if ($property.Value -is [string]) {
                    $Patterns.Add("$($property.Name.ToLowerInvariant())`0$($property.Value)")
                }
            }
            else {
                Add-PolicyRuleMatchPatterns -Object $property.Value -Patterns $Patterns
            }
        }
    }
}
