# Aplicação de reservas

Programa de terminal que usa o PostgreSQL instalado e o banco criado pelos scripts SQL. Não precisa de Docker.

Na pasta do projeto, pelo PowerShell:

```powershell
py -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
.\.venv\Scripts\python.exe app\main.py
```

O padrão é conectar em `localhost`, porta `5432`, banco `reserva_salas`. Se necessário, altere na execução:

```powershell
.\.venv\Scripts\python.exe app\main.py --host localhost --porta 5432 --banco reserva_salas
```

Informe um usuário do PostgreSQL e sua senha quando solicitado. O usuário precisa ter permissão para assumir a role `app_reservas`. Essa role não possui login próprio: o administrador precisa configurar uma conta de login e conceder a ela a role. Prefira uma conta sem privilégios de superusuário. Não salve senhas no repositório.

O menu consulta a agenda, cria e cancela reservas e mostra a ocupação mensal. Datas e horários são interpretados no fuso de São Paulo. As regras de reserva são verificadas pelo banco de dados. A ocupação mostra o resultado da última atualização da view materializada; um administrador pode atualizá-la no pgAdmin com `REFRESH MATERIALIZED VIEW public.mv_ocupacao_mensal;`.

As operações pedem IDs de usuário, sala ou reserva já existentes no banco. Uma falha de conexão pode indicar banco, porta, senha ou permissões incorretos.
