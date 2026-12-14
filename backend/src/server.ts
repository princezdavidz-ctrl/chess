import { createServer } from "node:http";

const port = Number(process.env.PORT ?? 3000);

const server = createServer((_request, response) => {
  response.writeHead(200, { "content-type": "application/json" });
  response.end(
    JSON.stringify({
      name: "Chess Underground API",
      status: "foundation",
      realMoneyEnabled: false,
    }),
  );
});

server.listen(port, () => {
  process.stdout.write(`Chess Underground API listening on ${port}\n`);
});
