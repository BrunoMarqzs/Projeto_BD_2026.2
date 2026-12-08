# Aplicação de reservas

Programa de terminal que usa o PostgreSQL instalado e o banco criado pelos scripts SQL. Não precisa de Docker.

Na pasta do projeto, pelo PowerShell:

```powershell
py -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
.\.venv\Scripts\python.exe app\reservas.py
```

A conexão usa, por padrão, `localhost`, porta `5432`, banco `reserva_salas` e usuário `app_reservas`. O programa pede a senha no terminal sem mostrá-la. As variáveis `PGHOST`, `PGPORT`, `PGDATABASE`, `PGUSER` e `PGPASSWORD` podem substituir os padrões quando necessário. Não coloque senhas no repositório.

O usuário de conexão precisa ter login e as permissões necessárias para acessar as views e funções. O menu consulta a agenda, cria e cancela reservas, mostra a ocupação mensal e oferece consultas auxiliares. As regras de reserva são verificadas pelo banco de dados; a consulta de ocupação solicita a atualização da view materializada.
