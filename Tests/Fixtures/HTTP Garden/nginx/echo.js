function encoded(text) {
    return Buffer.from(text).toString("hex");
}

// njs reads a header value as UTF-8 text and loses other bytes, so a value comes from its variable, as bytes.
function value(request, field) {
    const raw = request.rawVariables["http_" + field[0].toLowerCase().replace(/-/g, "_")];
    return raw && field[1].includes("\uFFFD") ? raw.toString("hex") : encoded(field[1]);
}

// njs throws "detached buffer" when the body it holds is empty.
function read(request) {
    try {
        return (request.requestBuffer || Buffer.from("")).toString("hex");
    } catch (error) {
        if (error.message === "detached buffer") return "";
        throw error;
    }
}

function answer(request) {
    const body = read(request);
    const lines = ["garden", encoded(request.method), encoded(request.variables.request_uri), body];
    request.rawHeadersIn.forEach((field) => lines.push(`${encoded(field[0])} ${value(request, field)}`));
    request.return(200, lines.join("\n"));
}

export default { answer };
