# Guía del alumnado: entregar el examen

## Parte A. Preparación (una sola vez, antes del examen)

Añadir una tarjeta de red exige apagar la máquina virtual, así que esto se hace un día antes y no al entregar.

1. **Apaga el servidor** SRV-DC01-XX.
2. En VirtualBox, abre **Configuración → Red → Adaptador 2**. Marca **Habilitar adaptador de red** y en **Conectado a** elige **Adaptador puente**. El Adaptador 1 (red interna) no se toca. (En VMware: Configuración de la máquina → Agregar → Adaptador de red → Bridged.)
3. **Enciende el servidor**, abre PowerShell como administrador y mira qué adaptador es el nuevo. Será el que **no** tiene la IP de tu red interna (normalmente «Ethernet 2»):

```powershell
Get-NetIPAddress -AddressFamily IPv4 | Format-Table InterfaceAlias, IPAddress
```

4. Cámbiale el nombre a PUENTE, impide que se registre en tu DNS y desactívalo. Sustituye "Ethernet 2" por el nombre que hayas visto en el paso anterior:

```powershell
Rename-NetAdapter -Name "Ethernet 2" -NewName "PUENTE"
Set-DnsClient -InterfaceAlias "PUENTE" -RegisterThisConnectionsAddress $false
Disable-NetAdapter -Name "PUENTE" -Confirm:$false
```

Al quedar desactivado, durante el examen tu servidor y tu cliente funcionan exactamente igual que siempre.

## Parte B. Al terminar el examen

1. En el servidor, abre PowerShell como administrador y ejecuta:

```powershell
Enable-NetAdapter -Name "PUENTE"
Start-Sleep -Seconds 15
$ip = (Get-NetIPAddress -InterfaceAlias "PUENTE" -AddressFamily IPv4).IPAddress
Write-Host "Servidor: $env:COMPUTERNAME   IP: $ip   Dominio: $((Get-ADDomain).NetBIOSName)" -ForegroundColor Green
```

2. Si la IP empieza por **169.254**, todavía no ha recibido dirección. Espera unos segundos y vuelve a ejecutar solo la línea `$ip = ...` y la de `Write-Host`.
3. **Levanta la mano** y dile al profesor la línea verde: servidor, IP y dominio. Si has cambiado la contraseña del administrador, díselo también.
4. **No toques nada más** hasta que el profesor te confirme que ha capturado tu informe.
