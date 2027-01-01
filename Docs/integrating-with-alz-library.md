# Integrating EPAC with the Azure Landing Zones Library

> [!TIP]
> With EPAC version 11 it is now easier to maintain custom configurations to help with the Azure Landing Zone sync process. Legacy methods will still work however it is recommended to update your policy structure file to the new method.

## Breaking changes and migration notes

Treat SLZ updates as a potential breaking-change event and validate generated artifacts before deployment.

### SLZ tag evolution can change generated assignment artifacts

Moving from older SLZ tags (for example `platform/slz/2026.02.2`) to newer tags (for example `platform/slz/2026.04.2`) can change:

- Assignment file names
- Assignment folder/category paths under `policyAssignments/SLZ/<pacSelector>`
- Assignment `nodeName` values
- Policy assignment names referenced in `defaultParameterValues`

This is a library-content change and can affect automation that depends on specific file paths or assignment names.

### EPAC SLZ structure output includes an additive mapping key

For SLZ, `New-ALZPolicyDefaultStructure` now includes `archetypeScopeMappings` in generated policy structure files. `Sync-ALZPolicyFromLibrary` uses this mapping to resolve scopes for archetypes that are applied to multiple management groups.

- ALZ and AMBA behavior remains unchanged.
- Existing ALZ and AMBA structure files do not require this key.

### Recommended upgrade workflow

1. Pin the ALZ Library tag in both generation and sync commands.
2. Run `New-ALZPolicyDefaultStructure` and `Sync-ALZPolicyFromLibrary` in an isolated Definitions folder.
3. Compare generated `policyStructures` and `policyAssignments` between old and new tags.
4. Update any downstream automation that relies on old folder names, file names, or assignment names.
5. Run `Build-DeploymentPlans` only after the artifact comparison is accepted.

### Review definitions retained from earlier ALZ library versions

During a full ALZ sync (not `-SyncAssignmentsOnly`), EPAC reports local policy and policy set definitions in the ALZ output folders whose names are not in the selected library version. These are review candidates, not proof that the definitions should be removed. The report does not delete or modify these files; some may be intentionally retained custom definitions. Review the reported names and paths and check existing assignment dependencies before making cleanup decisions.

## Pre-requisites

To use the ALZ policies in an environment successfully there are some Azure Resources that need to be created. This is normally completed by using one of the ALZ accelerators to deploy the environment however if you have written your own code or modified the default deployment ensure you have the following resources in place to support the ALZ policies.

- Log Analytics workspace
- DCR rules to support monitoring - [data collection rule templates](https://github.com/Azure/Enterprise-Scale/tree/main/eslzArm/resourceGroupTemplates)
- User Assigned Managed Identity to support Azure Monitor Agent - [sample template](https://github.com/Azure/Enterprise-Scale/blob/main/eslzArm/resourceGroupTemplates/userAssignedIdentity.json)

## Using the new Azure Landing Zone Library sync process

### Create a policy default structure file

This file contains information that drives the sync process. The file includes management group IDs, default enforcement mode, and parameter values. **It must be generated at least once before executing the sync process.**

1. Ensure that the EPAC module is up to date - required minimum version to use these features is 10.9.0.
2. Use the code below to clone the library repository and create the default file. There are examples below on how to run this command - you will only need to run one of these depending on your requirements.

   ```ps1
   # Create a Pac Environment default file for ALZ policies using the latest release of the ALZ Library release
   New-ALZPolicyDefaultStructure -DefinitionsRootFolder .\Definitions -Type ALZ -PacEnvironmentSelector "epac-dev"

   # Create a default file for ALZ policies specifying a tagged release of the ALZ Library 
   New-ALZPolicyDefaultStructure -DefinitionsRootFolder .\Definitions -Type ALZ -Tag "platform/alz/2026.11.0"

   # Create a default file for ALZ policies by providing a path to a cloned/modified library 
   New-ALZPolicyDefaultStructure -DefinitionsRootFolder .\Definitions -Type ALZ -LibraryPath <<path to library>>

   # Create a default file for AMBA policies using the latest release of the ALZ Library
   New-ALZPolicyDefaultStructure -DefinitionsRootFolder .\Definitions -Type AMBA
   ```

3. The file is generated in the `policyStructures` directory inside the DefinitionsRootFolder. It contains a representation of a management group structure, enforcement mode settings and required default parameter values. Update these values to match your environment.

   An example of where to update a parameter

   ```json
   "ama_vm_insights_data_collection_rule_id": {
     "policy_assignment_name": [
       "Deploy-VM-Monitoring",
       "Deploy-VMSS-Monitoring",
       "Deploy-vmHybr-Monitoring"
     ],
     "description": "The data collection rule id that should be used for the VM Insights deployment.",
     "parameters": {
       "parameter_name": "dcrResourceId",
       "value": "" // Update the value here as required by the description
     }
   }
   ```

   To set multiple parameters for the same assignment, use a `parameters` array. For example, add this entry under `defaultParameterValues` in the generated structure file:

   ```json
   "Enforce_GR_KeyVault_1": [
     {
       "policy_assignment_name": "Enforce-GR-KeyVault",
       "description": "Audit Key Vault purge protection and soft delete.",
       "parameters": [
         {
           "parameter_name": "effectKvPurgeProtection",
           "value": "Audit"
         },
         {
           "parameter_name": "effectKvSoftDelete",
           "value": "Audit"
         }
       ]
     }
   ]
   ```

   The sync applies both values wherever `Enforce-GR-KeyVault` is assigned, including platform and landing-zones management groups. Defaults do not create assignments themselves. Existing single-parameter objects and lists with separate entries per parameter remain supported. With `-EnableOverrides`, scope-specific parameter overrides take precedence over these defaults.

   ```ps1
   Sync-ALZPolicyFromLibrary -DefinitionsRootFolder .\Definitions -Type ALZ -PacEnvironmentSelector "test" -SyncAssignmentsOnly -CreateGuardrailAssignments
   ```

   Use the selector configured in `global-settings.jsonc`. `-CreateGuardrailAssignments` includes the optional guardrail assignments in addition to those already present in the library's base archetypes.

   An example of where to update a management group ID

   ```json
   "management": {
     "management_group_function": "Management",
     "value": "/providers/Microsoft.Management/managementGroups/management" //replace with your management group ID
   },
   ```

   Modify the default enforcement mode

   ```json
   "enforcementMode": "Default" // Can be Default or DoNotEnforce
   ```

   ALZ guardrail assignments (`Enforce-GR-*` and `Enforce-Encrypt-*`) retain the library assignment's enforcement mode instead of this global value. If the library assignment omits its mode, the global value is used. To change individual guardrails, configure `overrides.enforcementMode` in this structure file and sync with `-EnableOverrides`, as described below.

### Sync with ALZ Policy Repo

The next command will generate policy assignment files based on the values in this file, so ensure they are correct for your environment.

`Sync-ALZPolicyFromLibrary` uses unique temporary directories for its clones and removes only those directories on success or failure. Caller-supplied `-LibraryPath` checkouts and existing `temp` directories are preserved. Sync failures, including failed policy-definition or policy-set writes, raise terminating errors that callers can catch; an unhandled error returns a nonzero PowerShell process exit code. Output written before a failure is not rolled back.

Generated assignments omit unset `definitionVersion`, `nonComplianceMessages`, and `additionalRoleAssignments`. VM monitoring and change-tracking assignments only generate additional roles for nonblank target resource IDs, independently of the policy effect. When an assignment moves to another output folder, sync removes its old file within the selected environment without changing other environments.

For `Deploy-Private-DNS-Zones`, a missing or blank `private_dns_zone_subscription_id` produces a warning and skips that assignment while the remaining sync continues. Populate it to generate the assignment without invalid resource IDs or RBAC scopes. A missing or blank `private_dns_zone_resource_group_name` still raises an error when the subscription ID is populated. `private_dns_zone_region` is optional: when omitted or blank, sync preserves the library's original `privatelink.ne.*` zone name. Set it to the intended region before deploying if a region-specific zone is required. Australia Southeast uses the Azure Backup geo-code `ase`; region replacement is limited to the `privatelink.ne.*` zone name and does not change unrelated resource ID segments. Unrecognized regions or geo-codes produce a warning with the [Azure Backup geo-code reference](https://learn.microsoft.com/azure/backup/scripts/geo-code-list); verify these values before deploying.

1. Use the `Sync-ALZPolicyFromLibrary` command to sync the policy files and update scopes and parameters based on the information in the previously created file. There are examples below on how to run this command - you will only need to run one of these depending on your requirements. The files will be copied into their own folder to separate them from any definitions already in the repository.

   ```ps1
   # Sync the ALZ policies and assign to the "epac-dev" PAC environment.
   Sync-ALZPolicyFromLibrary -DefinitionsRootFolder .\Definitions -Type ALZ -PacEnvironmentSelector "epac-dev"

   # Sync the ALZ policies and assign to the "epac-dev" PAC environment. Specify a released version of the ALZ library
   Sync-ALZPolicyFromLibrary -DefinitionsRootFolder .\Definitions -Type ALZ -PacEnvironmentSelector "epac-dev" -Tag "platform/alz/2026.11.0"

   # Sync the ALZ policies from a cloned/modified library
   Sync-ALZPolicyFromLibrary -DefinitionsRootFolder .\Definitions -Type ALZ -PacEnvironmentSelector "epac-dev" -LibraryPath <<path to library>>

   # Sync the AMBA policies and assign to the "epac-dev" PAC environment.
   Sync-ALZPolicyFromLibrary -DefinitionsRootFolder .\Definitions -Type AMBA -PacEnvironmentSelector "epac-dev"

   # Sync the AMBA policies and assign to the "epac-dev" PAC environment. Specify a released version of the ALZ library
   Sync-ALZPolicyFromLibrary -DefinitionsRootFolder .\Definitions -Type AMBA -PacEnvironmentSelector "epac-dev" -Tag "platform/amba/2026.10.0"
   ```

   Carefully review the generated policy assignments and ensure all parameter and scope information is correct.

2. When complete, run `Build-DeploymentPlans` to ensure the correct changes are made. During the first sync for either a new or existing environment there will be many changes due to updating of the existing policies.

## Examples

### ALZ

```ps1
# Create a Pac Environment default file for ALZ policies using the latest release of the ALZ Library 
New-ALZPolicyDefaultStructure -DefinitionsRootFolder .\Definitions -Type ALZ -PacEnvironmentSelector "epac-dev"

# Sync the ALZ policies and assign to the "epac-dev" PAC environment.
Sync-ALZPolicyFromLibrary -DefinitionsRootFolder .\Definitions -Type ALZ -PacEnvironmentSelector "epac-dev"
```

### AMBA (ALZ)

For users interested in deploying the [Azure Monitor Baseline Alerts](https://azure.github.io/azure-monitor-baseline-alerts/welcome/) project with EPAC use the commands below.

> [!Note]
> It is recommended to review breaking changes on the [AMBA Releases](https://azure.github.io/azure-monitor-baseline-alerts/patterns/alz/HowTo/UpdateToNewReleases/) page to avoid unexpected failed policy deployments. In most cases, it's an update of a parameter type (i.e. String -> Array).

```ps1
# Create a Pac Environment default file for AMBA policies using the latest release of the ALZ Library 
New-ALZPolicyDefaultStructure -DefinitionsRootFolder .\Definitions -Type AMBA -PacEnvironmentSelector "epac-dev"

# Also create policyStructures\amba.policy_set_parameters.jsonc with every policy set parameter and its default value.
# Parameters that define allowed values include those values in a preceding JSONC comment.
New-ALZPolicyDefaultStructure -DefinitionsRootFolder .\Definitions -Type AMBA -PacEnvironmentSelector "epac-dev" -GenerateParameterFile

# Sync the AMBA policies and assign to the "epac-dev" PAC environment.
Sync-ALZPolicyFromLibrary -DefinitionsRootFolder .\Definitions -Type AMBA -PacEnvironmentSelector "epac-dev"

# Use the generated parameter file when creating assignments. defaultParameterValues takes priority over the
# parameter file, and only effective values that differ from policy set defaults are emitted.
Sync-ALZPolicyFromLibrary -DefinitionsRootFolder .\Definitions -Type AMBA -PacEnvironmentSelector "epac-dev" -ParameterFile .\Definitions\policyStructures\amba.policy_set_parameters.jsonc

# Archetype and enforcement overrides can still be enabled; overrides.parameters is ignored when -ParameterFile is supplied.
Sync-ALZPolicyFromLibrary -DefinitionsRootFolder .\Definitions -Type AMBA -PacEnvironmentSelector "epac-dev" -ParameterFile .\Definitions\policyStructures\amba.policy_set_parameters.jsonc -EnableOverrides
```

The Azure Monitor Baseline Alerts project also provides a number of policy definitions not included in the ALZ Library. To sync these definitions use the `-SyncAMBAExtendedPolicies` switch as below when syncing the AMBA policies. The extended repository uses a sparse checkout of `services`, avoiding the deeply nested documentation files that can exceed Windows path limits. Long-path support is enabled for this clone only; no global Git settings are changed.

```ps1
# Sync the AMBA policies and extended policies and assign to the "epac-dev" PAC environment.
Sync-ALZPolicyFromLibrary -DefinitionsRootFolder .\Definitions -Type AMBA -PacEnvironmentSelector "epac-dev" -SyncAMBAExtendedPolicies
```

To limit extended definitions, edit `ambaExtendedPolicyFilters` in the generated AMBA structure file:

```json
"ambaExtendedPolicyFilters": {
  "include": {
    "OR": [
      { "type": "folder", "pattern": "^ApiManagement/" },
      {
        "AND": [
          { "type": "folder", "pattern": "^Compute/" },
          {
            "OR": [
              { "type": "file", "pattern": "CPU" },
              { "type": "file", "pattern": "Memory" }
            ]
          }
        ]
      }
    ]
  },
  "exclude": {
    "AND": [
      { "type": "folder", "pattern": "^ApiManagement/" },
      { "type": "file", "pattern": "TotalRequests.*\\.json$" }
    ]
  }
}
```

Each selector uses `type: "folder"` or `type: "file"` and a `pattern`. A folder selector matches the source directory relative to the AMBA repository's `services` folder, using `/` separators without a trailing slash (for example `ApiManagement/service/policy`). A file selector matches the source file name **including** `.json`, not the policy's `name` property. Patterns are case-insensitive .NET regular expressions; escape backslashes in JSON as shown above.

`include` and `exclude` each accept a selector or nested `AND`/`OR` groups containing arrays of selectors or further groups. `AND` requires every child to match; `OR` requires at least one. Nesting explicitly determines how mixed expressions are evaluated. A matching exclusion always rejects the file, even if it matches inclusion. Omitted `include` includes everything; omitted `exclude` excludes nothing. An empty `AND` matches everything and an empty `OR` matches nothing. New AMBA structures contain `include: { "AND": [] }` and `exclude: { "OR": [] }`, preserving the existing sync-all behavior, as does omitting `ambaExtendedPolicyFilters` entirely. Invalid configurations or regex expressions stop the sync before definitions are written.

Filters apply only with `-Type AMBA -SyncAMBAExtendedPolicies` and do not affect definitions from the ALZ Library, assignments, or `-SyncAssignmentsOnly`. Every extended sync compares local definitions with the complete current `services` catalogue before applying filters, then removes identifiable extended files that are no longer selected. Broadening or removing filters restores matching definitions. A valid filter matching nothing removes all identifiable extended files; an empty or unreadable source catalogue stops cleanup instead.

No manifest or other tracking file is created or required. A local file is identifiable only when its expected output path and full generated JSON content match the current source definition (JSON formatting differences are ignored). Normal ALZ Library output paths are protected. Invalid filters, source parsing errors, or extended write failures prevent pruning. PAC selectors write to the same AMBA definitions folder, so the latest extended sync determines that shared set.

Files that cannot be identified, including locally modified files and files whose source was changed, renamed, or removed upstream, are reported as **ambiguous** and left untouched (including when selected for sync). Without stored ownership, upstream changes cannot be distinguished safely from local customization. Review these warnings manually; to regenerate an ambiguous extended file from the current source, remove it locally after reviewing or backing up your changes and rerun the sync. Any manifest generated by an earlier version is ignored and can be removed manually.

After extended-policy cleanup, completely empty subfolders under `policyDefinitions\AMBA` are removed from the deepest level upward. The AMBA root, symbolic links/junctions, and folders containing any files (including hidden files) are preserved. This folder cleanup runs only with extended-policy reconciliation.

Cleanup deletes local definition files and empty folders only, not Azure resources. Any subsequent Azure deletions are governed by the normal EPAC deployment plan and desired-state configuration. Update custom assignments or initiatives that reference definitions you filter out.

### SLZ

For users interested in deploying the [Sovereignty Policy Baseline](https://github.com/Azure/sovereign-landing-zone/blob/main/docs/scenarios/Sovereignty-Baseline-Policy-Initiatives.md) project with EPAC use the commands below.

```ps1
# Create a Pac Environment default file for SLZ policies using the latest release of the ALZ Library 
New-ALZPolicyDefaultStructure -DefinitionsRootFolder .\Definitions -Type SLZ -PacEnvironmentSelector "epac-dev"

# Sync the SLZ policies and assign to the "epac-dev" PAC environment.
Sync-ALZPolicyFromLibrary -DefinitionsRootFolder .\Definitions -Type SLZ -PacEnvironmentSelector "epac-dev"
```

### MLZ

[Mission Landing Zone](https://github.com/Azure/missionlz) (MLZ) is an Azure landing zone for SCCA-compliant organizations. Unlike ALZ, AMBA, FSI and SLZ it is **not** published through the Azure Landing Zones Library, so the MLZ type uses a completely separate code path.

```ps1
# Create a Pac Environment default file for MLZ policies
New-ALZPolicyDefaultStructure -DefinitionsRootFolder .\Definitions -Type MLZ -PacEnvironmentSelector "epac-dev"
```

Notes specific to MLZ:

- No library repository is cloned and the `-Tag` parameter is not required (and is ignored for tag validation), so the command works without network access.
- MLZ assigns policy at **subscription** scope rather than management group scope. The generated file contains a single placeholder entry which must be updated with your MLZ subscription ID.

  ```json
  "mlz": {
    "management_group_function": "Mission Landing Zone",
    "value": "/subscriptions/00000000-0000-0000-0000-000000000000" // replace with your MLZ subscription ID
  }
  ```

- `defaultParameterValues` only contains the handful of values that the MLZ deployment injects at runtime and which cannot be read from the missionlz repository. Populate them before running the sync; each one is applied to every assignment that needs it, under whichever parameter name that baseline uses.

  | Structure file value | Applied to |
  | --- | --- |
  | `log_analytics_workspace_resource_id` | `NISTRev4`, `IL5`, `Deploy-VM-Agents`, `Deploy-VMSS-Agents` |
  | `log_analytics_workspace_customer_id` | `CMMC` — this is the workspace **customer ID** (a GUID), not the resource ID |
  | `windows_administrators_group_membership` | `NISTRev4`, `IL5`, `CMMC` |
  | `windows_administrators_group_exclusions` | `CMMC`, pre-filled with `admin` to match the MLZ deployment |

  The compliance baselines themselves (CMMC, IL5, NIST SP 800-53 Rev. 4 and Rev. 5) carry several hundred parameters between them. Those are **not** stubbed into the structure file - they are read from the missionlz repository during the sync step.

#### Syncing MLZ assignments

```ps1
# Generate the MLZ policy assignments
Sync-ALZPolicyFromLibrary -DefinitionsRootFolder .\Definitions -Type MLZ -PacEnvironmentSelector "epac-dev"
```

This clones <https://github.com/Azure/missionlz>, reads the assignment parameter files from `src/policies` and writes the assignments to `Definitions\policyAssignments\MLZ\<PacEnvironmentSelector>\<management_group_function>\`. Use `-LibraryPath` to point at an existing local checkout instead of cloning.

MLZ has no custom policy or policy set definitions - every baseline is a built-in initiative - so nothing is written to `policyDefinitions` or `policySetDefinitions`. `-SyncAssignmentsOnly` therefore has no effect, and `-CreateGuardrailAssignments`, `-EnableOverrides` and `-SyncAMBAExtendedPolicies` are not applicable.

Six assignments are generated:

| File | Initiative |
| --- | --- |
| `CMMC.jsonc` | CMMC Level 3 |
| `IL5.jsonc` | DoD Impact Level 5 |
| `NISTRev4.jsonc` | NIST SP 800-53 Rev. 4 |
| `NISTRev5.jsonc` | NIST SP 800-53 Rev. 5 |
| `Deploy-VM-Agents.jsonc` | Virtual machine monitoring agents |
| `Deploy-VMSS-Agents.jsonc` | Virtual machine scale set monitoring agents |

The MLZ deployment assigns exactly one compliance baseline per resource group. EPAC generates all of the applicable baselines so you can choose between them - delete the assignment files you do not want before deploying, otherwise overlapping baselines are applied to the same subscription.

##### Cloud specific behaviour

The MLZ deployment branches on the Azure environment, and the sync reproduces this using the `cloud` property of the PAC environment in `global-settings.jsonc` that matches `-PacEnvironmentSelector`. If it cannot be resolved, `AzureCloud` is assumed and a warning is emitted.

- **`AzureCloud`** - the deployment maps IL5 to NIST SP 800-53 Rev. 4, so `IL5.jsonc` is **not** generated (`NISTRev4.jsonc` covers it). The CMMC assignment additionally receives the Windows administrators group include and exclude parameters.
- **Any other cloud** (for example `AzureUSGovernment`) - all six assignments are generated and the two CMMC administrators group parameters are omitted.

Changing the cloud and re-running the sync removes any assignment file that is no longer generated, so the switch is handled in both directions.

##### Other notes

- missionlz has no usable release tag - its only tag predates the current `src/policies` content - so the default branch is cloned. Generated output can therefore change when the upstream repository changes. The `Check MLZ Policy Changes` workflow (`.github/workflows/check-mlz-policy-changes.yaml`) runs daily and raises an issue when `src/policies` or `src/modules/policy-assignment.bicep` change upstream, so the sync scripts can be reviewed against them.
- The sync warns if the subscription scope is still the placeholder or if any of the runtime values above are still empty. It completes anyway so the output can be inspected.
- Role assignments and policy remediation tasks created by the MLZ deployment are not reproduced. Configure those through the usual EPAC mechanisms.

## Advanced Scenarios

Using the format of the Azure Landing Zones repository it is possible to enable some advanced scenarios. Many of these are based around customization to the recommended ALZ management group structure. It is recommended to maintain your own fork of the ALZ Library in some of these cases.

### Maintaining multiple ALZ/AMBA environments

If you need to have separate parameter values or different management group names for different PAC environments you can follow steps below.

1. Generate a policy structure file using `New-ALZPolicyDefaultStructure` and specify the `-PacEnvironmentSelector` parameter.

   This generates a standard file structure however the file's name will now include the Pac Selector given. This default structure will now be used every time you run the "Sync-ALZPolicyFromLibrary" command with the matching PacEnvironmentSelector.

   For example: -

   ```text
   alz.policy_default_structure.<PAC SELECTOR>.jsonc
   ```

2. When syncing policies run the `Sync-ALZPolicyFromLibrary` once for each PAC Environment. A folder specific for that Pac Selector will now be placed within the ALZ Type.

### Custom management group structure (Requires EPAC v11)

Azure environments may not always be aligned with the default management group structure suggested by Azure Landing Zones. In this case you can modify the policy structure file to include new management groups and ignore existing ones from the CAF aligned groups.

In the example below it follows a typical customer customization where instead of having a corp/online management group structure it has been elected to use a non-production/production management group structure.

The updated management group structure would follow similar to below:-

```text
--Azure Landing Zones MG
 |_Non-Production MG
 |_ Production MG
```

To enable this scenario we need to add the custom archetypes to the policy structure file using the new `overrides` key as below:-

```json
{
  "overrides":{
    "archetypes": {
      "custom": [
        {
          "name": "production",
          "type": "new",
          "policy_assignments": [
            "Audit-PeDnsZones",
            "Deny-HybridNetworking",
            "Deny-Public-Endpoints",
            "Deny-Public-IP-On-NIC",
            "Deploy-Private-DNS-Zones"
          ]
        },
        {
          "name": "non-production",
          "type": "new",
          "policy_assignments": [
            "Audit-PeDnsZones",
            "Deny-HybridNetworking",
            "Deny-Public-Endpoints",
            "Deny-Public-IP-On-NIC",
            "Deploy-Private-DNS-Zones"
          ]
        }
      ]
    }
  }
}
```

We also have to add the new management groups to the `managementGroupNameMappings` key so that EPAC knows which scope to assign the assignments to.

```json
{
  "managementGroupNameMappings": {
    "production": {
      "management_group_function": "Production",
      "value": [
        "/providers/Microsoft.Management/managementGroups/production",
        "/providers/Microsoft.Management/managementGroups/prod"
      ]
    },
    "nonproduction": {
      "management_group_function": "Non-Production",
      "value": "/providers/Microsoft.Management/managementGroups/nonproduction"
    }
  }
}
```

Now run the sync process using a command similar to below. Ensure the `-EnableOverrides` parameter is added.

```ps1
Sync-ALZPolicyFromLibrary.ps1 -DefinitionsRootFolder .\Definitions\ -Type ALZ -PacEnvironmentSelector epac-dev -EnableOverrides
```

### Customize an existing archetype (Requires EPAC v11)

An existing archetype can be customized by adding or removing policy assignments - to do this use a block like below in the `overrides` key.

```json
{
  "overrides":{
    "archetypes": {
      "custom": [
        {
          "name": "identity", // Name of the built-in archetype to customize
          "type": "existing",
          "policy_assignments_to_add": [
            "Audit-PeDnsZones"
          ],
          "policy_assignments_to_remove": [
            "Deny-Public-IP"
          ]
        }
      ]
    }
  }
}
```

For `policy_assignments_to_add`, each entry can be either:

- A string assignment/policy name (must be 24 characters or fewer for management-group assignment scope)
- An object with `policy_name` and `assignment_name` to override the generated assignment name (useful when `policy_name` is longer than 24 characters)

Example override object:

```json
{
  "policy_assignments_to_add": [
    {
      "policy_name": "Audit-MachineLearning-PrivateEndpointId",
      "assignment_name": "Audit-ML-PEndpointId"
    }
  ]
}
```

### Create a new archetype based on an existing archetype (Requires EPAC v11)

You can create a new archetype based on an existing by using a structure similar to the block below.

```json
{
  "overrides":{
    "archetypes": {
      "custom": [
        {
          "name": "custom_identity", 
          "type": "existing",
          "based_on": "identity", // Name of the built-in archetype to customize
          "policy_assignments_to_add": [
            "Audit-PeDnsZones"
          ],
          "policy_assignments_to_remove": [
            "Deny-Public-IP"
          ]
        }
      ]
    }
  }
}
```

You will need to add the new archetype to the management group name mappings and include the assigned scope. 

### Ignore an archetype (Requires EPAC v11)

To stop assignments for an archetype from being created add the archetype name to the `overrides` key as below.

```json
{
  "overrides": {
    "archetypes": {
      "ignore": [
        "corp",
        "online",
        "security"
      ]
    }
  }
}
```
Run a sync using the `-EnableOverrides` parameter and any assignments aligned to these archetypes will not have files created. 

### Modify a parameter for a specific archetype (Requires EPAC v11)

To specify or modify a parameter for a specific archetype you can specify it using the `overrides` key in the policy structure file. The example below shows how to overwrite the Log Analytics workspace for a specific policy assignment.

```json
{
  "overrides": {
    "parameters": {
      "root": [ // Archetype Id
        {
          "policy_assignment_name": "Deploy-AzActivity-Log",
          "parameters": [
            {
              "parameter_name": "logAnalytics",
              "value": "/subscriptions/11111111-1111-1111-1111-11111111111/resourcegroups/placeholder/providers/Microsoft.OperationalInsights/workspaces/placeholder-la"
            }
          ]
        }
      ]
    }
  }
}
```

Run a sync using the `-EnableOverrides` parameter and the parameters will be updated. This can be used to override parameters in the `defaultParameterValues` section. 

### Modify the enforcement mode for an assignment (Requires EPAC v11)

The `enforcementMode` key in the structure file sets the initial value for assignments, except ALZ guardrails, which retain their library enforcement mode when specified. Individual overrides take precedence over both the global value and the library guardrail mode. The key for each enforcement mode is the assignment `nodeName` (i.e. `"<archetypeName>/<assignmentName>"`).

```json
"overrides": {
    "enforcementMode": {
      "Default": [
        "landing_zones/Enforce-GR-Kubernetes0"
      ],
      "DoNotEnforce": [
        "root/Audit-TrustedLaunch",
        "root/Audit-ResourceRGLocation"
      ]
    }
  }
```

Each entry in the array is the `nodeName` of the assignment as it appears in the generated assignment file (e.g. `"root/Audit-ResourceRGLocation"`). Assignments listed under `"DoNotEnforce"` will have their enforcement mode set to `DoNotEnforce`, while those under `"Default"` will be set explicitly to `Default`. In this example Kubernetes guardrails are enforced in `landing_zones`; the same assignment in `platform` retains its library mode.

Run a sync using the `-EnableOverrides` parameter and the enforcement mode will be updated.

### Assign an archetype to multiple management groups (Requires EPAC v11)

Management group name mappings now accept an array of values instead of just a string. This allows you to assign an archetypes default assignments to multiple scopes. 

```json
"corp": {
      "management_group_function": "Corp",
      "value": [
        "/providers/Microsoft.Management/managementGroups/corp-mg-1",
        "/providers/Microsoft.Management/managementGroups/corp-mg-2"
      ]
    }
```

### Assign multiple archetypes to one management group (SLZ)

SLZ architecture definitions can map multiple archetypes to a single management group. When `New-ALZPolicyDefaultStructure` is run for `-Type SLZ`, the generated policy structure file now includes an `archetypeScopeMappings` section. `Sync-ALZPolicyFromLibrary` uses this section to resolve archetype assignment scopes, which ensures assignments are created with valid scopes instead of null values for composite SLZ archetypes.

ALZ and AMBA behavior is unchanged. They continue to use `managementGroupNameMappings` and do not require `archetypeScopeMappings`.

### Disabling / Changing specific parameters

If you are using EPAC v11 please refer to the section above for modifying a parameter for a specific archetype as it works best for single parameters. If you have to modify the same parameter for a number of ALZ assignments you can use the process below. 

If you need to disable a single policy parameter, such as the 'effect' for a specific policy within an assignment, add that parameter to your default file structure to ensure it is not overwritten when running the **Sync-ALZPolicyFromLibrary** command.

An example of disabling the **"Configure Microsoft Defender for Key Vault plan"** in the **"Deploy-MDFC-Config-H224"** Policy Assignment.

```json
"enableAscForKeyVault_effect": {
      "policy_assignment_name": [
        "Deploy-MDFC-Config-H224"
      ],
      "description": "Enable or disable the execution of the Key Vault DFC policy.",
      "parameters": {
        "parameter_name": "enableAscForKeyVault",
        "value": "Disabled" // Update the value here as required by the description
      }
    }
```

### Deploying Workload Specific Compliance Guardrails (Requires EPAC v11)

> [!NOTE]
> This process has recently changed and guardrail assignments are now placed into the corresponding management groups (by default these are `platform` and `landing_zones` archetypes.)

By default ALZ specifies deploying all the guardrail policies to the `platform` and `landingzones` management group and when the `Sync-ALZPolicyFromLibrary` with the `-CreateGuardrailAssignments` parameter command runs it will generate assignments which are scoped to these management groups.

To deploy guardrails assignments to a different scope or management group use the process described above to override the default assignments. The v11 process for changing parameter values and adding new parameters also works for the guardrail assignments. 

Example to generate assignments with guardrails assignments included.

```ps1
# Sync the ALZ policies and assign to the "epac-dev" PAC environment.
Sync-ALZPolicyFromLibrary -DefinitionsRootFolder .\Definitions -Type ALZ -PacEnvironmentSelector "epac-dev" -CreateGuardrailAssignments
```

### Using a custom library for custom management group structures (Required EPAC v10 - migrate to the new process above)

Azure environments may not always be aligned with the default management group structure suggested by Azure Landing Zones. In this case it is required to maintain your own version of the Azure Landing Zone library repository and make changes in there to the default structure. This will increase the overall complexity in maintaining synchronization as you will have to manage any updates to the forked repository.

In the example below it follows a typical customer customization where instead of having a corp/online management group structure it has been elected to use a non-production/production management group structure.

The updated management group structure would follow similar to below:-

```text
--Azure Landing Zones MG
 |_Non-Production MG
 |_ Production MG
```

1. Create a fork of the [Azure Landing Zone Library](https://github.com/Azure/Azure-Landing-Zones-Library) and clone it locally. When later running the `New-ALZPolicyDefaultStructure` and `Sync-ALZPolicyFromLibrary` commands you will need to ensure the `-LibraryPath` parameter points to this cloned repo.
2. For ALZ there are two files which need to be updated - firstly we need to add the new management group archetypes into the `\platform\alz\architecture_definitions\alz.alz_architecture_definition.json` file. In this example I will remove the `corp` and `online` entries from this file and replace them with a non-production and production key as below:-

   ```json
   {
     "archetypes": [
       "non-production"
     ],
     "display_name": "Non-Production",
     "exists": false,
     "id": "non-production",
     "parent_id": "landingzones"
   },
   {
     "archetypes": [
       "production"
     ],
     "display_name": "Production",
     "exists": false,
     "id": "production",
     "parent_id": "landingzones"
   }
   ```

3. Now that the new archetypes have been added there needs to be archetype definition files created - which tie together which assignments are associated to these archetypes. For this example we will apply the same assignments as what would have been applied to the `corp` management group to the new management groups.

4. In the forked repository in the folder `\platform\alz\archetype_definitions` we can copy the `corp.alz_archetype_definition.json` file twice and rename it to `non-production.alz_archetype_definition.json` and `production.alz_archetype_definition.json`. For each file update the `name` key in the file to match e.g.

   ```json
   {
     "$schema": "https://raw.githubusercontent.com/Azure/Azure-Landing-Zones-Library/main/schemas/archetype_definition.json",
     "name": "production",
     "policy_assignments": [
       "Audit-PeDnsZones",
       "Deny-HybridNetworking",
       "Deny-Public-Endpoints",
       "Deny-Public-IP-On-NIC",
       "Deploy-Private-DNS-Zones"
     ],
     "policy_definitions": [],
     "policy_set_definitions": [],
     "role_definitions": []
   }
   ```

5. Since the `corp` and `online` archetypes no longer exist I can rename the archetype files for these with a `.bak` extension so the sync script does not include them.

6. The new structure file can now be generated - for example:-

   ```ps1
   New-ALZPolicyDefaultStructure -DefinitionsRootFolder .\Definitions\ -Type ALZ -LibraryPath ..\alz-library-fork\ -PacEnvironmentSelector epac-dev
   ```

   This file will contain the new management groups in the structure file as below:-

   ```json
   "non-production": {
     "value": "/providers/Microsoft.Management/managementGroups/non-production",
     "management_group_function": "Non-Production"
   },
   "production": {
     "value": "/providers/Microsoft.Management/managementGroups/production",
     "management_group_function": "Production"
   }
   ```

7. Run the sync command to import the policies and generate the assignments - for example:-

   ```ps1
   Sync-ALZPolicyFromLibrary.ps1 -DefinitionsRootFolder .\Definitions\ -Type ALZ -LibraryPath ..\alz-library-fork\ -PacEnvironmentSelector epac-dev
   ```

8. There are now two new folders in the `policyAssignments\ALZ` folder as below, and looking at the assigned scope for the assignments we can see they are going to be assigned to the correct management group.

   ![Assignment File Overview Diagram](Images/new-management-groups.png)

   ```json
   "scope": {
     "epac-dev": [
       "/providers/Microsoft.Management/managementGroups/non-production"
     ]
   }
   ```

9. When maintaining parity with updates from the ALZ team including policy changes and new assignments it will be necessary to sync your forked repo and carefully check the incoming changes.

### Migrating from the legacy sync process to the new sync process

The process to migrate from the legacy sync process to the new process mainly involves changes to how the assignment files are generated and maintained. If the environment structure is well-aligned to the Cloud Adoption Framework the process will be fairly seamless. For environments which aren't aligned it will present a little bit more of a challenge however the initial complexity is balanced by less maintenance in the future when synchronizing.

### *Cloud Adoption Framework Aligned*

Use the process [documented here](integrating-with-alz-library.md#using-the-new-azure-landing-zone-library-sync-process).

Ensure that the management groups and the parameter values are updated in the newly generated structure file. When synchronizing and running the build plan changes should be fairly minimal as all the assignments already exist - but any discrepancies should be examined as to why changes are being made.

### *Cloud Adoption Framework Unaligned*

Because the environment is not aligned to CAF - the sync process using the legacy method will already require a number of changes to the default assignment files. In this case it is best to maintain a [custom library](integrating-with-alz-library.md#using-a-custom-library-for-custom-management-group-structures).

Carefully add the new archetypes to the cloned library - ensuring that all assignments are included.

Again the sync process should be fairly simple as all the assignments already exist - however there will be more assignment files to manage. Setting up the custom library properly will ensure a seamless transition.

### Using EPAC to manage ALZ policies in place of Terraform

If you are using Terraform to manage ALZ policies but are planning on integrating EPAC - you must stop Terraform from managing the policies.

Depending on the method of deployment for your Terraform based ALZ you can use the links below to find files which can override the default archetypes containing the policy definitions and assignments. Use these in your Terraform repo to remove its ability to manage policy.

- Azure Verified Module - avm-ptn-alz - <https://github.com/anwather/epac-removetf-avm>
- Legacy CAF module - terraform-azurerm-caf-enterprise-scale - <https://github.com/anwather/epac-removetf>

## Regression testing harness

To help validate ALZ, AMBA, and SLZ sync behavior consistently, use the regression harness script below.

```ps1
# Run regression checks for ALZ, AMBA and SLZ using the latest library tags
./Scripts/CloudAdoptionFramework/Test-ALZSyncRegression.ps1 \
  -DefinitionsRootFolder .\Definitions \
  -PacEnvironmentSelector "epac-dev" \
  -Types ALZ,AMBA,SLZ \
  -CleanOutput
```

The script performs:
- Structure generation for each requested type.
- Assignment sync for each requested type.
- Scope validation (no null/empty scope entries in generated assignments).
- SLZ validation for `archetypeScopeMappings`.
- ALZ/AMBA validation to ensure `archetypeScopeMappings` is not introduced.

Optional: compare ALZ/AMBA outputs against a known baseline folder.

```ps1
./Scripts/CloudAdoptionFramework/Test-ALZSyncRegression.ps1 \
  -DefinitionsRootFolder .\Definitions \
  -PacEnvironmentSelector "epac-dev" \
  -Types ALZ,AMBA,SLZ \
  -BaselineDefinitionsRootFolder .\Definitions-Baseline
```
