// Startet den Austausch-Dienst der App am PC, damit scripts/exchange_test.py ihn gegen den Gast testen kann.
// Aufruf: exchange <ordner> <geheimnis> <port> <code>; empfangener Text landet in <ordner>.text
import Foundation
setvbuf(stdout, nil, _IONBF, 0)
let a = CommandLine.arguments
let folder = URL(fileURLWithPath: a[1])
let exchange = PureDarwinExchange(folder: folder, token: a[2]) { text in
    try? Data(text.utf8).write(to: URL(fileURLWithPath: a[1] + ".text"))
}
precondition(PureDarwinExchange.newToken().count == 32 && PureDarwinExchange.newToken() != PureDarwinExchange.newToken())
exchange.pairing = PureDarwinPairing(code: a[4])
precondition(PureDarwinPairing().code.count == 6 && !PureDarwinPairing(code: "123456", lifetime: -1).accepts("123456"))
precondition(PureDarwinPairing(code: "123456").command() == "curl -s 10.0.2.2:48620/123456|sh")
guard exchange.start(port: UInt16(a[3])!) else { print("Port belegt"); exit(1) }
guard exchange.start(port: UInt16(a[3])!) else { print("Neustart fehlgeschlagen"); exit(1) }  // wie nach dem Hintergrund
print("bereit")
while true { sleep(3600) }
