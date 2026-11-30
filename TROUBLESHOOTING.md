# Troubleshooting

## Port already in use

If port 3000 is busy:

```bash
lsof -i :3000
```

If port 5173 is busy:

```bash
lsof -i :5173
```

## Check containers

```bash
docker compose ps
```

## View backend logs

```bash
docker compose logs backend
```

## View database logs

```bash
docker compose logs postgres
```

## View all logs

```bash
docker compose logs -f
```

## Rebuild from scratch

```bash
docker compose down -v
docker compose up --build
```

The `-v` option deletes the local PostgreSQL volume, so use it only when you are okay with resetting the development database.
