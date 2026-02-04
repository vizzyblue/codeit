const http = require("http");
const fs = require("fs");
const path = require("path");
const { URL } = require("url");

const PORT = process.env.PORT || 3000;
const publicDir = path.join(__dirname, "public");

const sendJson = (res, statusCode, payload) => {
  res.writeHead(statusCode, { "Content-Type": "application/json" });
  res.end(JSON.stringify(payload));
};

const parseBody = (req) =>
  new Promise((resolve, reject) => {
    let data = "";
    req.on("data", (chunk) => {
      data += chunk;
    });
    req.on("end", () => {
      if (!data) {
        resolve({});
        return;
      }
      try {
        resolve(JSON.parse(data));
      } catch (error) {
        reject(error);
      }
    });
  });

const handleRebalance = (req, res) => {
  parseBody(req)
    .then((body) => {
      const amountA = Number(body.amountA) || 0;
      const amountB = Number(body.amountB) || 0;
      const priceA = Number(body.priceA) || 0;
      const priceB = Number(body.priceB) || 0;
      const targetWeightA = Number(body.targetWeightA) || 0;

      if (amountA < 0 || amountB < 0 || priceA <= 0 || priceB <= 0) {
        sendJson(res, 400, { error: "Invalid inputs" });
        return;
      }

      if (targetWeightA < 0 || targetWeightA > 100) {
        sendJson(res, 400, { error: "Target weight must be 0-100" });
        return;
      }

      const valueA = amountA * priceA;
      const valueB = amountB * priceB;
      const totalValue = valueA + valueB;

      if (totalValue === 0) {
        sendJson(res, 200, {
          valueA,
          valueB,
          totalValue,
          desiredValueA: 0,
          action: "none",
          amountIn: 0,
          tokenIn: null,
          tokenOut: null,
        });
        return;
      }

      const desiredValueA = (totalValue * targetWeightA) / 100;
      let action = "none";
      let amountIn = 0;
      let tokenIn = null;
      let tokenOut = null;

      if (valueA > desiredValueA) {
        const excessValueA = valueA - desiredValueA;
        amountIn = excessValueA / priceA;
        action = "swap";
        tokenIn = "Token A";
        tokenOut = "Token B";
      } else if (valueA < desiredValueA) {
        const deficitValueA = desiredValueA - valueA;
        amountIn = deficitValueA / priceB;
        action = "swap";
        tokenIn = "Token B";
        tokenOut = "Token A";
      }

      sendJson(res, 200, {
        valueA,
        valueB,
        totalValue,
        desiredValueA,
        action,
        amountIn,
        tokenIn,
        tokenOut,
      });
    })
    .catch(() => {
      sendJson(res, 400, { error: "Invalid JSON" });
    });
};

const serveStatic = (req, res, pathname) => {
  const safePath = pathname === "/" ? "/index.html" : pathname;
  const filePath = path.join(publicDir, safePath);

  if (!filePath.startsWith(publicDir)) {
    res.writeHead(403);
    res.end("Forbidden");
    return;
  }

  fs.readFile(filePath, (err, data) => {
    if (err) {
      res.writeHead(404);
      res.end("Not found");
      return;
    }

    const ext = path.extname(filePath);
    const contentType =
      ext === ".css"
        ? "text/css"
        : ext === ".js"
        ? "application/javascript"
        : "text/html";

    res.writeHead(200, { "Content-Type": contentType });
    res.end(data);
  });
};

const server = http.createServer((req, res) => {
  const url = new URL(req.url, `http://${req.headers.host}`);

  if (req.method === "GET" && url.pathname === "/api/health") {
    sendJson(res, 200, { status: "ok" });
    return;
  }

  if (req.method === "POST" && url.pathname === "/api/rebalance") {
    handleRebalance(req, res);
    return;
  }

  if (req.method === "GET") {
    serveStatic(req, res, url.pathname);
    return;
  }

  res.writeHead(405);
  res.end("Method not allowed");
});

server.listen(PORT, () => {
  console.log(`AutoBalancedPool demo running on http://localhost:${PORT}`);
});
