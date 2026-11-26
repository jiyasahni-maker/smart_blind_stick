/*
  SMART BLIND STICK - COMPLETE HARDWARE TEST FIRMWARE
  ESP32 + 3 HC-SR04 + MPU6050 + Rain Sensor + SOS + Buzzer

  FEATURES:
  1. Front / Left / Right obstacle detection
  2. Filtered ultrasonic readings
  3. Obstacle severity
  4. SOS button
  5. Buzzer alerts
  6. Rain sensor calibration monitor
  7. MPU6050 tilt / slope detection
  8. Sudden orientation-change detection
  9. Experimental stair-like movement detection

  IMPORTANT:
  - Rain sensor is a CONTACT water sensor.
  - MPU mounted on stick detects stick orientation/movement,
    not a person's body fall.
  - Stair and terrain classifications are experimental.
*/

#include <Wire.h>
#include <math.h>
#include <BLEDevice.h>
#include <BLEServer.h>
#include <BLEUtils.h>
#include <BLE2902.h>
#include <string>


// =====================================================
// PIN CONFIGURATION
// =====================================================

// FRONT ULTRASONIC
#define FRONT_TRIG 25
#define FRONT_ECHO 26

// LEFT ULTRASONIC
#define LEFT_TRIG 27
#define LEFT_ECHO 33

// RIGHT ULTRASONIC
#define RIGHT_TRIG 14
#define RIGHT_ECHO 13

// MPU6050
#define MPU_SDA 21
#define MPU_SCL 22
#define MPU_ADDR 0x68

// RAIN SENSOR
#define RAIN_PIN 34
#define RAIN_CALIBRATION_MODE false

const int RAIN_WET_THRESHOLD = 3200;
const int RAIN_DRY_THRESHOLD = 3600;

const unsigned long RAIN_DRY_CONFIRM_TIME = 2000;

bool rainDetected = false;
unsigned long rainDryStartTime = 0;

// SOS BUTTON
#define SOS_PIN 32

// BUZZER
#define BUZZER_PIN 18

// =====================================================
// CONFIGURATION
// =====================================================

// Ultrasonic thresholds in cm
// FRONT sensor: longer warning range because it faces the walking path.
const float CRITICAL_DISTANCE = 20.0;
const float DANGER_DISTANCE   = 40.0;
const float WARNING_DISTANCE  = 70.0;
const float CAUTION_DISTANCE  = 100.0;

// SIDE sensors: shorter, lower-priority zones so nearby walls do not
// constantly trigger the same alerts as an obstacle directly ahead.
const float SIDE_DANGER_DISTANCE  = 12.0;
const float SIDE_WARNING_DISTANCE = 25.0;
const float SIDE_CAUTION_DISTANCE = 40.0;

// MPU configuration: ignore small mounting offsets and gentle tilts.
const float SLOPE_ANGLE_THRESHOLD = 20.0;
const float STEEP_ANGLE_THRESHOLD = 35.0;

// A slope must remain present for this duration
const unsigned long SLOPE_CONFIRM_TIME = 2000;

// Sudden orientation change threshold
const float ORIENTATION_CHANGE_THRESHOLD = 18.0;

// Acceleration magnitude thresholds
const float IMPACT_THRESHOLD_G = 2.0;
const float MOTION_THRESHOLD_G = 1.25;

// Stair-like movement detection
const unsigned long STAIR_WINDOW = 5000;
const int STAIR_IMPACT_COUNT_REQUIRED = 3;

// =====================================================
// RAIN CALIBRATION
// =====================================================

// FIRST RUN:
// Leave calibration mode ON.
// Observe the values when the sensor is dry and wet.
//
// AFTER CALIBRATION:
// Replace these values using your real readings.
//
// NOTE:
// Many rain modules decrease ADC values when wet,
// but yours must be tested to confirm.



// Example placeholders ONLY.
// DO NOT use these thresholds as final values.


// =====================================================
// GLOBAL VARIABLES
// =====================================================

float frontDistance = -1;
float leftDistance = -1;
float rightDistance = -1;

float frontFiltered = -1;
float leftFiltered = -1;
float rightFiltered = -1;

int rainRaw = 0;
int rainMillivolts = 0;

bool sosPressed = false;

float accelX = 0;
float accelY = 0;
float accelZ = 0;

float gyroX = 0;
float gyroY = 0;
float gyroZ = 0;

float accelMagnitude = 0;

float pitch = 0;
float roll = 0;

float previousPitch = 0;
float previousRoll = 0;

float orientationChange = 0;

bool mpuAvailable = false;

String terrainStatus = "NORMAL";

unsigned long slopeStartTime = 0;
unsigned long lastMPURead = 0;
unsigned long lastDashboard = 0;
unsigned long lastRainRead = 0;

unsigned long lastImpactTime = 0;

int stairImpactCount = 0;

bool slopeDetected = false;
bool steepSlopeDetected = false;

bool buzzerState = false;
bool buzzerEnabled = true;
unsigned long buzzerTimer = 0;

int currentAlertLevel = 0;

// =====================================================
// BLUETOOTH LOW ENERGY (BLE) - NORDIC UART STYLE SERVICE
// =====================================================

#define BLE_SERVICE_UUID        "6E400001-B5A3-F393-E0A9-E50E24DCCA9E"
#define BLE_CHARACTERISTIC_RX   "6E400002-B5A3-F393-E0A9-E50E24DCCA9E"
#define BLE_CHARACTERISTIC_TX   "6E400003-B5A3-F393-E0A9-E50E24DCCA9E"

BLECharacteristic *txCharacteristic = nullptr;
BLEServer *bleServer = nullptr;
bool deviceConnected = false;
unsigned long lastBLEUpdate = 0;

class SmartStickServerCallbacks : public BLEServerCallbacks {
  void onConnect(BLEServer *server) override {
    deviceConnected = true;
    Serial.println("[BLE] PHONE CONNECTED");
  }

  void onDisconnect(BLEServer *server) override {
    deviceConnected = false;
    Serial.println("[BLE] PHONE DISCONNECTED - advertising restarted");
    BLEDevice::startAdvertising();
  }
};

class SmartStickReceiveCallbacks : public BLECharacteristicCallbacks {
  void onWrite(BLECharacteristic *characteristic) override {
    String command = characteristic->getValue();
    if (command.length() > 0) {
      Serial.print("[BLE] COMMAND FROM PHONE: ");
      Serial.println(command);
      command.trim();
      if (command == "B1") {
        buzzerEnabled = true;
        Serial.println("[BLE] STICK BUZZER ENABLED");
      } else if (command == "B0") {
        buzzerEnabled = false;
        buzzerState = false;
        digitalWrite(BUZZER_PIN, LOW);
        Serial.println("[BLE] STICK BUZZER DISABLED (SOS override remains active)");
      }
    }
  }
};

void initializeBLE() {
  BLEDevice::init("SMART_STICK");
  BLEDevice::setMTU(185);

  bleServer = BLEDevice::createServer();
  bleServer->setCallbacks(new SmartStickServerCallbacks());

  BLEService *service = bleServer->createService(BLE_SERVICE_UUID);

  txCharacteristic = service->createCharacteristic(
    BLE_CHARACTERISTIC_TX,
    BLECharacteristic::PROPERTY_NOTIFY | BLECharacteristic::PROPERTY_READ
  );
  txCharacteristic->addDescriptor(new BLE2902());

  BLECharacteristic *rxCharacteristic = service->createCharacteristic(
    BLE_CHARACTERISTIC_RX,
    BLECharacteristic::PROPERTY_WRITE | BLECharacteristic::PROPERTY_WRITE_NR
  );
  rxCharacteristic->setCallbacks(new SmartStickReceiveCallbacks());

  service->start();

  BLEAdvertising *advertising = BLEDevice::getAdvertising();
  advertising->addServiceUUID(BLE_SERVICE_UUID);
  advertising->start();

  Serial.println("[BLE] SMART_STICK is advertising");
}

// JSON requires null (not the text NA) for an unavailable distance.
// Distances are rounded to whole centimetres to keep the BLE packet compact.
String distanceForBLE(float distance) {
  if (distance < 0) return "null";
  return String(distance, 0);
}

void sendBLEData() {
  if (!deviceConnected || txCharacteristic == nullptr) return;
  if (millis() - lastBLEUpdate < 1000) return;

  // Keep this JSON packet within the 182-byte notification payload
  // available when the configured ATT MTU of 185 is negotiated.
  // Raw rain ADC/millivolt diagnostics remain available in Serial Monitor;
  // the app receives the rain classification instead.
  String packet = "{\"front_cm\":" + distanceForBLE(frontFiltered) +
                  ",\"left_cm\":" + distanceForBLE(leftFiltered) +
                  ",\"right_cm\":" + distanceForBLE(rightFiltered) +
                  ",\"rain_status\":\"" + getRainStatus() + "\"" +
                  ",\"mpu_ok\":" + String(mpuAvailable ? "true" : "false") +
                  ",\"pitch\":" + String(pitch, 1) +
                  ",\"roll\":" + String(roll, 1) +
                  ",\"terrain\":\"" + terrainStatus + "\"" +
                  ",\"sos\":" + String(sosPressed ? "true" : "false") +
                  ",\"alert_level\":" + String(currentAlertLevel) + "}";

  Serial.print("[BLE] JSON bytes: ");
  Serial.println(packet.length());
  Serial.println(packet);

  // Do not send an oversized notification as a truncated JSON document.
  if (packet.length() > 182) {
    Serial.println("[BLE ERROR] JSON exceeds 182 bytes; notification skipped");
    lastBLEUpdate = millis();
    return;
  }

  txCharacteristic->setValue(packet.c_str());
  txCharacteristic->notify();
  lastBLEUpdate = millis();
}



// =====================================================
// ULTRASONIC FILTER
// =====================================================

#define FILTER_SIZE 3

float frontHistory[FILTER_SIZE];
float leftHistory[FILTER_SIZE];
float rightHistory[FILTER_SIZE];

int frontIndex = 0;
int leftIndex = 0;
int rightIndex = 0;

int frontCount = 0;
int leftCount = 0;
int rightCount = 0;

// =====================================================
// MPU FALL / STAIR / IMPACT STATE
// =====================================================

unsigned long stairWindowStart = 0;

bool impactDetected = false;
unsigned long impactTimestamp = 0;

// =====================================================
// SETUP
// =====================================================

void setup() {

  Serial.begin(115200);
  delay(1000);

  Serial.println();
  Serial.println("========================================");
  Serial.println(" SMART BLIND STICK - FULL TEST SYSTEM");
  Serial.println("========================================");

  // Ultrasonic pins
  pinMode(FRONT_TRIG, OUTPUT);
  pinMode(FRONT_ECHO, INPUT);

  pinMode(LEFT_TRIG, OUTPUT);
  pinMode(LEFT_ECHO, INPUT);

  pinMode(RIGHT_TRIG, OUTPUT);
  pinMode(RIGHT_ECHO, INPUT);

  digitalWrite(FRONT_TRIG, LOW);
  digitalWrite(LEFT_TRIG, LOW);
  digitalWrite(RIGHT_TRIG, LOW);

  // Rain sensor
  pinMode(RAIN_PIN, INPUT);
  analogReadResolution(12);

  // SOS
  pinMode(SOS_PIN, INPUT_PULLUP);

  // Buzzer
  pinMode(BUZZER_PIN, OUTPUT);
  digitalWrite(BUZZER_PIN, LOW);

  // MPU
  Wire.begin(MPU_SDA, MPU_SCL);

  mpuAvailable = initializeMPU();

  Serial.println();

  if (mpuAvailable) {
    Serial.println("[MPU6050] Connected successfully");
  } else {
    Serial.println("[MPU6050] ERROR - not detected");
  }

  Serial.println("[SYSTEM] Initialization complete");
  Serial.println();

  if (RAIN_CALIBRATION_MODE) {
    Serial.println("RAIN CALIBRATION MODE ENABLED");
    Serial.println("Record dry / drops / wet plate values.");
  }

  Serial.println();

  // Start BLE after sensor initialization.
  initializeBLE();
}

// =====================================================
// MAIN LOOP
// =====================================================

void loop() {

  // 1. SOS
  sosPressed = (digitalRead(SOS_PIN) == LOW);

  // 2. Ultrasonic readings
  // HC-SR04 modules can hear another sensor's echo (cross-talk).
  // Trigger one sensor, then allow its echoes to die away before
  // triggering the next sensor. Keep the existing pin assignments.
  frontDistance = readUltrasonic(FRONT_TRIG, FRONT_ECHO);
  delay(60);

  leftDistance = readUltrasonic(LEFT_TRIG, LEFT_ECHO);
  delay(60);

  rightDistance = readUltrasonic(RIGHT_TRIG, RIGHT_ECHO);
  delay(60);

  // 3. Filtering
  frontFiltered = filterDistance(
    frontDistance, frontHistory, frontIndex, frontCount
  );

  leftFiltered = filterDistance(
    leftDistance, leftHistory, leftIndex, leftCount
  );

  rightFiltered = filterDistance(
    rightDistance, rightHistory, rightIndex, rightCount
  );

  // 4. Rain
  if (millis() - lastRainRead >= 100) {
  readRainSensor();
  updateRainDetection();
  lastRainRead = millis();
}

  // 5. MPU
  if (mpuAvailable && millis() - lastMPURead >= 100) {
    readMPU();
    analyzeMPU();
    lastMPURead = millis();
  }

  // 6. Obstacle severity
  int obstacleLevel = calculateObstacleLevel();

  // 7. Alert priority
  currentAlertLevel = calculateOverallAlert(obstacleLevel);

  // 8. Buzzer
  updateBuzzer();

  // 9. Dashboard
  if (millis() - lastDashboard >= 1000) {
    printDashboard();
    lastDashboard = millis();
  }

  // Send the latest sensor state to the phone once per second.
  sendBLEData();

  delay(30);
}

// =====================================================
// ULTRASONIC FUNCTIONS
// =====================================================

float readUltrasonic(int trigPin, int echoPin) {

  digitalWrite(trigPin, LOW);
  delayMicroseconds(3);

  digitalWrite(trigPin, HIGH);
  delayMicroseconds(10);

  digitalWrite(trigPin, LOW);

  unsigned long duration = pulseIn(echoPin, HIGH, 25000);

  if (duration == 0) {
    return -1;
  }

  float distance = duration * 0.0343 / 2.0;

  // Reject impossible / unreliable measurements
  if (distance < 3.0 || distance > 400.0) {
    return -1;
  }

  return distance;
}

// =====================================================
// DISTANCE FILTER
// =====================================================

float filterDistance(
  float value,
  float history[],
  int &index,
  int &count
) {

  if (value < 0) {
    return -1;
  }

  history[index] = value;

  index = (index + 1) % FILTER_SIZE;

  if (count < FILTER_SIZE) {
    count++;
  }

  float sum = 0;

  for (int i = 0; i < count; i++) {
    sum += history[i];
  }

  return sum / count;
}

// =====================================================
// OBSTACLE LEVEL
// =====================================================

int calculateObstacleLevel() {

  int level = 0;

  // FRONT: full severity because this sensor faces the walking path.
  if (frontFiltered > 0) {
    if (frontFiltered <= CRITICAL_DISTANCE) {
      level = max(level, 4);
    }
    else if (frontFiltered <= DANGER_DISTANCE) {
      level = max(level, 3);
    }
    else if (frontFiltered <= WARNING_DISTANCE) {
      level = max(level, 2);
    }
    else if (frontFiltered <= CAUTION_DISTANCE) {
      level = max(level, 1);
    }
  }

  // LEFT: shorter range and capped at danger level.
  if (leftFiltered > 0) {
    if (leftFiltered <= SIDE_DANGER_DISTANCE) {
      level = max(level, 3);
    }
    else if (leftFiltered <= SIDE_WARNING_DISTANCE) {
      level = max(level, 2);
    }
    else if (leftFiltered <= SIDE_CAUTION_DISTANCE) {
      level = max(level, 1);
    }
  }

  // RIGHT: same conservative side-zone behaviour.
  if (rightFiltered > 0) {
    if (rightFiltered <= SIDE_DANGER_DISTANCE) {
      level = max(level, 3);
    }
    else if (rightFiltered <= SIDE_WARNING_DISTANCE) {
      level = max(level, 2);
    }
    else if (rightFiltered <= SIDE_CAUTION_DISTANCE) {
      level = max(level, 1);
    }
  }

  return level;
}

// =====================================================
// MPU INITIALIZATION
// =====================================================

bool initializeMPU() {

  Wire.beginTransmission(MPU_ADDR);
  Wire.write(0x6B);
  Wire.write(0x00);

  if (Wire.endTransmission() != 0) {
    return false;
  }

  delay(100);

  return true;
}

// =====================================================
// MPU READ
// =====================================================

bool readMPU() {

  Wire.beginTransmission(MPU_ADDR);
  Wire.write(0x3B);

  if (Wire.endTransmission(false) != 0) {
    return false;
  }

  if (Wire.requestFrom(MPU_ADDR, 14, true) != 14) {
    return false;
  }

  int16_t rawAX = Wire.read() << 8 | Wire.read();
  int16_t rawAY = Wire.read() << 8 | Wire.read();
  int16_t rawAZ = Wire.read() << 8 | Wire.read();

  int16_t temperatureRaw = Wire.read() << 8 | Wire.read();

  int16_t rawGX = Wire.read() << 8 | Wire.read();
  int16_t rawGY = Wire.read() << 8 | Wire.read();
  int16_t rawGZ = Wire.read() << 8 | Wire.read();

  // Accelerometer: ±2g range
  accelX = rawAX / 16384.0;
  accelY = rawAY / 16384.0;
  accelZ = rawAZ / 16384.0;

  // Gyroscope: ±250 degrees/second
  gyroX = rawGX / 131.0;
  gyroY = rawGY / 131.0;
  gyroZ = rawGZ / 131.0;

  accelMagnitude = sqrt(
    accelX * accelX +
    accelY * accelY +
    accelZ * accelZ
  );

  // Calculate stick orientation from gravity
  pitch = atan2(
    accelX,
    sqrt(accelY * accelY + accelZ * accelZ)
  ) * 180.0 / PI;

  roll = atan2(accelY, accelZ) * 180.0 / PI;

  return true;
}

// =====================================================
// MPU ANALYSIS
// =====================================================

void analyzeMPU() {

  orientationChange =
    abs(pitch - previousPitch) +
    abs(roll - previousRoll);

  previousPitch = pitch;
  previousRoll = roll;

  // Reset stair window
  if (millis() - stairWindowStart > STAIR_WINDOW) {
    stairWindowStart = millis();
    stairImpactCount = 0;
  }

  // ---------------------------------------------------
  // IMPACT DETECTION
  // ---------------------------------------------------

  if (accelMagnitude >= IMPACT_THRESHOLD_G) {

    impactDetected = true;
    impactTimestamp = millis();

    stairImpactCount++;
  }

  // ---------------------------------------------------
  // SLOPE DETECTION
  // ---------------------------------------------------

  float maximumTilt = max(abs(pitch), abs(roll));

  if (maximumTilt >= SLOPE_ANGLE_THRESHOLD) {

    if (slopeStartTime == 0) {
      slopeStartTime = millis();
    }

    if (millis() - slopeStartTime >= SLOPE_CONFIRM_TIME) {
      slopeDetected = true;
    }

  } else {

    slopeStartTime = 0;
    slopeDetected = false;
  }

  steepSlopeDetected =
    maximumTilt >= STEEP_ANGLE_THRESHOLD;

  // ---------------------------------------------------
  // TERRAIN CLASSIFICATION
  // ---------------------------------------------------

  if (steepSlopeDetected) {

    terrainStatus = "STEEP INCLINATION";
  }

  else if (slopeDetected) {

    terrainStatus = "SLOPE / RAMP";
  }

  else if (
    stairImpactCount >= STAIR_IMPACT_COUNT_REQUIRED &&
    millis() - stairWindowStart <= STAIR_WINDOW
  ) {

    terrainStatus = "STAIR-LIKE MOVEMENT";
  }

  else if (orientationChange >= ORIENTATION_CHANGE_THRESHOLD) {

    terrainStatus = "SUDDEN STICK MOVEMENT";
  }

  else {

    terrainStatus = "NORMAL";
  }
}

// =====================================================
// RAIN SENSOR
// =====================================================

void updateRainDetection() {

  // Water detected: activate immediately.
  if (rainRaw <= RAIN_WET_THRESHOLD) {
    rainDetected = true;
    rainDryStartTime = 0;
  }

  // Sensor appears dry: wait before clearing detection.
  else if (rainRaw >= RAIN_DRY_THRESHOLD) {

    if (rainDryStartTime == 0) {
      rainDryStartTime = millis();
    }

    if (millis() - rainDryStartTime >= RAIN_DRY_CONFIRM_TIME) {
      rainDetected = false;
    }
  }

  // Middle range: preserve the previous detection state.
  else {
    rainDryStartTime = 0;
  }
}
void readRainSensor() {
  rainRaw = analogRead(RAIN_PIN);
  rainMillivolts = analogReadMilliVolts(RAIN_PIN);
}
// =====================================================
// RAIN CLASSIFICATION
// =====================================================

String getRainStatus() {
  return rainDetected ? "WATER CONTACT" : "DRY";
}

// =====================================================
// ALERT PRIORITY
// =====================================================

int calculateOverallAlert(int obstacleLevel) {

  // SOS has highest priority
  if (sosPressed) {
    return 5;
  }

  // Obstacle alert
  if (obstacleLevel >= 4) {
    return 4;
  }

  if (obstacleLevel == 3) {
    return 3;
  }

  if (obstacleLevel == 2) {
    return 2;
  }

  if (obstacleLevel == 1) {
    return 1;
  }

  // Terrain alert
  if (terrainStatus == "STEEP INCLINATION") {
    return 3;
  }

  if (terrainStatus == "SLOPE / RAMP") {
    return 2;
  }

  if (terrainStatus == "STAIR-LIKE MOVEMENT") {
    return 2;
  }

  if (terrainStatus == "SUDDEN STICK MOVEMENT") {
    return 1;
  }
if (rainDetected) return 1;
  return 0;
}

// =====================================================
// BUZZER
// =====================================================

void updateBuzzer() {

  unsigned long now = millis();

  // SOS - rapid repeating
  if (currentAlertLevel == 5) {

    if (now - buzzerTimer >= 150) {

      buzzerState = !buzzerState;

      digitalWrite(
        BUZZER_PIN,
        buzzerState ? HIGH : LOW
      );

      buzzerTimer = now;
    }

    return;
  }

  // Respect the app's buzzer setting for normal alerts. SOS always overrides it.
  if (!buzzerEnabled && currentAlertLevel != 5) {
    digitalWrite(BUZZER_PIN, LOW);
    buzzerState = false;
    return;
  }

  // CRITICAL obstacle
  if (currentAlertLevel == 4) {

    digitalWrite(BUZZER_PIN, HIGH);
    return;
  }

  // DANGER
  if (currentAlertLevel == 3) {

    if (now - buzzerTimer >= 250) {

      buzzerState = !buzzerState;

      digitalWrite(
        BUZZER_PIN,
        buzzerState ? HIGH : LOW
      );

      buzzerTimer = now;
    }

    return;
  }

  // WARNING
  if (currentAlertLevel == 2) {

    if (now - buzzerTimer >= 500) {

      buzzerState = !buzzerState;

      digitalWrite(
        BUZZER_PIN,
        buzzerState ? HIGH : LOW
      );

      buzzerTimer = now;
    }

    return;
  }

  // CAUTION
  if (currentAlertLevel == 1) {

    if (now - buzzerTimer >= 1000) {

      buzzerState = !buzzerState;

      digitalWrite(
        BUZZER_PIN,
        buzzerState ? HIGH : LOW
      );

      buzzerTimer = now;
    }

    return;
  }

  // No alert
  digitalWrite(BUZZER_PIN, LOW);
  buzzerState = false;
}

// =====================================================
// DASHBOARD
// =====================================================

void printDashboard() {

  Serial.println();
  Serial.println("========================================");
  Serial.println("          SMART BLIND STICK");
  Serial.println("========================================");

  // Ultrasonic
  Serial.print("FRONT: ");
  printDistance(frontFiltered);

  Serial.print(" | LEFT: ");
  printDistance(leftFiltered);

  Serial.print(" | RIGHT: ");
  printDistance(rightFiltered);

  Serial.println();

  // Rain
  Serial.print("RAIN ADC: ");
  Serial.print(rainRaw);

  Serial.print(" | ");
  Serial.print(rainMillivolts);
  Serial.print(" mV");

  Serial.print(" | STATUS: ");
  Serial.println(getRainStatus());

  // MPU
  if (mpuAvailable) {

    Serial.print("ACCEL: ");
    Serial.print(accelMagnitude, 2);
    Serial.print(" g");

    Serial.print(" | PITCH: ");
    Serial.print(pitch, 1);
    Serial.print(" deg");

    Serial.print(" | ROLL: ");
    Serial.print(roll, 1);
    Serial.print(" deg");

    Serial.print(" | GYRO: ");
    Serial.print(gyroX, 1);
    Serial.print(",");
    Serial.print(gyroY, 1);
    Serial.print(",");
    Serial.print(gyroZ, 1);

    Serial.println();

    Serial.print("TERRAIN: ");
    Serial.println(terrainStatus);
  }

  // SOS
  Serial.print("SOS: ");
  Serial.println(sosPressed ? "PRESSED" : "NORMAL");

  // Alert
  Serial.print("ALERT LEVEL: ");
  Serial.println(currentAlertLevel);

  Serial.println("========================================");
}

// =====================================================
// PRINT DISTANCE
// =====================================================

void printDistance(float distance) {

  if (distance < 0) {
    Serial.print("NO ECHO");
  }
  else {
    Serial.print(distance, 1);
    Serial.print(" cm");
  }
}