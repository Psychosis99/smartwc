/*
 * SmartWC — Arduino UNO motor controller
 *
 * L298N wiring (ENA & ENB jumpered to 5 V for fixed full speed):
 *
 *   IN1 → pin 5   IN2 → pin 6     Motor A  (left wheel)
 *   IN3 → pin 7   IN4 → pin 8     Motor B  (right wheel)
 *
 * Serial: 9600 baud, single-byte commands over USB
 *   'F' forward   'B' back   'L' left   'R' right   'S' stop
 *
 * Calibration hints:
 *   Motor spins backward  → swap that motor's two wires on the L298N output terminals
 *   Left and right feel swapped → swap Motor A and Motor B terminal connections
 */

#define IN1 5
#define IN2 6
#define IN3 7
#define IN4 8

void setup() {
  Serial.begin(9600);
  pinMode(IN1, OUTPUT);
  pinMode(IN2, OUTPUT);
  pinMode(IN3, OUTPUT);
  pinMode(IN4, OUTPUT);
  motorStop();
}

void loop() {
  if (!Serial.available()) return;
  switch ((char)Serial.read()) {
    case 'F': motorForward(); break;
    case 'B': motorBack();    break;
    case 'L': motorLeft();    break;
    case 'R': motorRight();   break;
    case 'S': motorStop();    break;
  }
}

// IN1/IN2 = left motor   IN3/IN4 = right motor
// HIGH/LOW = forward     LOW/HIGH = backward     HIGH/HIGH = active brake

void motorForward() {
  digitalWrite(IN1, HIGH); digitalWrite(IN2, LOW);
  digitalWrite(IN3, HIGH); digitalWrite(IN4, LOW);
}

void motorBack() {
  digitalWrite(IN1, LOW);  digitalWrite(IN2, HIGH);
  digitalWrite(IN3, LOW);  digitalWrite(IN4, HIGH);
}

void motorLeft() {
  digitalWrite(IN1, LOW);  digitalWrite(IN2, HIGH);  // left wheel backward
  digitalWrite(IN3, HIGH); digitalWrite(IN4, LOW);   // right wheel forward
}

void motorRight() {
  digitalWrite(IN1, HIGH); digitalWrite(IN2, LOW);   // left wheel forward
  digitalWrite(IN3, LOW);  digitalWrite(IN4, HIGH);  // right wheel backward
}

void motorStop() {
  digitalWrite(IN1, HIGH); digitalWrite(IN2, HIGH);  // active brake
  digitalWrite(IN3, HIGH); digitalWrite(IN4, HIGH);
}
