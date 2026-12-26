# Glossary

Words DotForge uses in a particular way. A term is added when it has caused confusion or a reader would
have to guess. No implementation details here.

- **All-users module:** a PowerShell module installed for everyone on the PC. Changing it needs
  administrator rights.
- **DotForge-managed module:** a PowerShell module that one of DotForge's tool records installs from the
  PowerShell Gallery. DotForge looks after its version, through `Update-DFTool`.
- **Prune:** remove older installed versions of a module and keep the newest. It never removes the module
  itself.
- **Scope:** who a module is installed for, either you or everyone on the PC.
- **Your module:** any other module you installed from a gallery. DotForge changes it only when you ask.
