$DevRoot="C:\Users\igewe\workspace"

[Environment]::SetEnvironmentVariable(
"DEVROOT",
$DevRoot,
"Machine"
)

[Environment]::SetEnvironmentVariable(
"PROJECTS",
"$DevRoot\Projects",
"Machine"
)

[Environment]::SetEnvironmentVariable(
"CONTAINERS",
"$DevRoot\Containers",
"Machine"
)

[Environment]::SetEnvironmentVariable(
"BACKUPS",
"$DevRoot\Backups",
"Machine"
)

[Environment]::SetEnvironmentVariable(
"CONFIG",
"$DevRoot\Config",
"Machine"
)