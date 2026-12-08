# Aplicação de reservas

Programa de terminal que usa o PostgreSQL instalado e o banco criado pelos scripts SQL. Não precisa de Docker.

Na pasta do projeto, pelo PowerShell:

```powershell
py -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
.\.venv\Scripts\python.exe app\reservas.py
```

A conexão usa as variáveis de ambiente `PGHOST`, `PGPORT`, `PGDATABASE`, `PGUSER` e `PGPASSWORD`. Os padrões são `localhost`, porta `5432`, banco `reservas` e usuário `app_reservas`. Ajuste-os para a instalação utilizada e não coloque senhas no repositório. Também é possível usar o arquivo de senhas do PostgreSQL.

O usuário de conexão precisa ter login e as permissões necessárias para acessar as views e funções. O menu consulta a agenda, cria e cancela reservas, mostra a ocupação mensal e oferece consultas auxiliares. As regras de reserva são verificadas pelo banco de dados; a consulta de ocupação solicita a atualização da view materializada.
