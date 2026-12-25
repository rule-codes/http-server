const http = require("http");

const encoded = (text) => Buffer.from(text, "latin1").toString("hex");

http
  .createServer((request, response) => {
    const body = [];
    request.on("data", (chunk) => body.push(chunk));
    request.on("end", () => {
      const lines = ["garden", encoded(request.method), encoded(request.url), Buffer.concat(body).toString("hex")];
      for (let i = 0; i < request.rawHeaders.length; i += 2) {
        lines.push(`${encoded(request.rawHeaders[i])} ${encoded(request.rawHeaders[i + 1])}`);
      }
      response.end(lines.join("\n"));
    });
  })
  .listen(8082, "127.0.0.1");
