#include <Arduino.h>
#include <BLEDevice.h>
#include <BLEServer.h>
#include <BLESecurity.h>
#include <mbedtls/aes.h>
#include <esp_gap_ble_api.h>

static esp_ble_bond_dev_t owner;
static volatile bool paired=false, scanning=false, restartSoon=false;
static volatile int power=-127;
static volatile uint32_t seen=0, radio=0, hits=0;
static uint32_t until=0;
static portMUX_TYPE sampleMux=portMUX_INITIALIZER_UNLOCKED;
static BLEAdvertising* ad;
static bool validOwner() {
  int count=1;
  return esp_ble_get_bond_device_num()==1 &&
    esp_ble_get_bond_device_list(&count,&owner)==ESP_OK && count==1 &&
    (owner.bond_key.key_mask & ESP_BLE_ID_KEY_MASK);
}
static bool matches(const uint8_t* addr) {
  if(!memcmp(owner.bd_addr,addr,6) || !memcmp(owner.bond_key.pid_key.static_addr,addr,6)) return true;
  if((addr[0]&0xc0)!=0x40) return false;
  uint8_t key[16],in[16]={},out[16];
  for(int i=0;i<16;i++)key[i]=owner.bond_key.pid_key.irk[15-i];
  memcpy(in+13,addr,3);
  mbedtls_aes_context ctx;
  mbedtls_aes_init(&ctx);
  bool ok=mbedtls_aes_setkey_enc(&ctx,key,128)==0 &&
    mbedtls_aes_crypt_ecb(&ctx,MBEDTLS_AES_ENCRYPT,in,out)==0 && !memcmp(out+13,addr+3,3);
  mbedtls_aes_free(&ctx);
  return ok;
}
static void gap(esp_gap_ble_cb_event_t evt,esp_ble_gap_cb_param_t* p){
  if(evt==ESP_GAP_BLE_AUTH_CMPL_EVT && p->ble_security.auth_cmpl.success) restartSoon=true;
  if(!paired)return;
  if(evt==ESP_GAP_BLE_SCAN_PARAM_SET_COMPLETE_EVT)esp_ble_gap_start_scanning(0);
  if(evt==ESP_GAP_BLE_SCAN_START_COMPLETE_EVT)scanning=p->scan_start_cmpl.status==ESP_BT_STATUS_SUCCESS;
  if(evt==ESP_GAP_BLE_SCAN_STOP_COMPLETE_EVT)scanning=false;
  if(evt==ESP_GAP_BLE_SCAN_RESULT_EVT && p->scan_rst.search_evt==ESP_GAP_SEARCH_INQ_RES_EVT){
    radio=millis();
    if(matches(p->scan_rst.bda)){
      portENTER_CRITICAL(&sampleMux);
      power=p->scan_rst.rssi;seen=radio;hits++;
      portEXIT_CRITICAL(&sampleMux);
    }
  }
}
void setup(){
  Serial.begin(115200);
  BLEDevice::init("Desk C3");
  BLEDevice::setCustomGapHandler(gap);
  paired=validOwner();
  if(paired){
    static esp_ble_scan_params_t scan={BLE_SCAN_TYPE_PASSIVE,BLE_ADDR_TYPE_PUBLIC,BLE_SCAN_FILTER_ALLOW_ALL,160,144,BLE_SCAN_DUPLICATE_DISABLE};
    esp_ble_gap_set_scan_params(&scan);
    return;
  }
  BLEDevice::setEncryptionLevel(ESP_BLE_SEC_ENCRYPT);
  auto security=new BLESecurity();
  security->setAuthenticationMode(ESP_LE_AUTH_REQ_SC_BOND);
  security->setCapability(ESP_IO_CAP_NONE);
  security->setInitEncryptionKey(ESP_BLE_ENC_KEY_MASK|ESP_BLE_ID_KEY_MASK);
  security->setRespEncryptionKey(ESP_BLE_ENC_KEY_MASK|ESP_BLE_ID_KEY_MASK);
  auto server=BLEDevice::createServer();
  auto svc=server->createService(BLEUUID((uint16_t)0x180a));
  auto info=svc->createCharacteristic(BLEUUID((uint16_t)0x2a24),BLECharacteristic::PROPERTY_READ);
  info->setAccessPermissions(ESP_GATT_PERM_READ_ENCRYPTED);
  info->setValue("Desk C3");
  svc->start();
  ad=BLEDevice::getAdvertising();
  BLEAdvertisementData data;
  data.setFlags(0x06);
  data.setName("Desk C3");
  // Service solicitation for discovery in iOS Bluetooth Settings. No notification subscription.
  uint8_t solicitation[]={17,0x15,0xd0,0x00,0x2d,0x12,0x1e,0x4b,0x0f,0xa4,0x99,0x4e,0xce,0xb5,0x31,0xf4,0x05,0x79};
  data.addData(std::string((char*)solicitation,sizeof(solicitation)));
  ad->setAdvertisementData(data);
}
void loop(){
  if(restartSoon){delay(1800);ESP.restart();}
  if(!paired && Serial.available() && Serial.readStringUntil('\n')=="PAIR" && esp_ble_get_bond_device_num()==0){
    ad->start();until=millis()+180000;
  }
  // Paired mode exposes only read-only telemetry. Never block BLE on serial input.
  static char query[8];
  static bool burst=false;
  static uint32_t started=0,lastExtra=0,reported=0;
  static uint8_t length=0;
  if(paired)for(int i=0;i<16 && Serial.available();i++){
    char ch=Serial.read();
    if(ch=='\n'){
      query[length]=0;length=0;
      if(!strcmp(query,"BURST")){started=millis();burst=true;}
      if(!strcmp(query,"INFO"))
        Serial.printf("C3INFO %s %llu %u %u %u %u %u\n",DESK_VERSION,
          (unsigned long long)esp_timer_get_time()/1000000ULL,ESP.getFreeHeap(),
          ESP.getMinFreeHeap(),ESP.getFlashChipSize(),ESP.getCpuFreqMHz(),ESP.getChipRevision());
    }else if(length<sizeof(query)-1)query[length++]=ch;
  }
  uint32_t now=millis();
  if(until && (int32_t)(now-until)>=0){ad->stop();until=0;}
  static uint32_t last=0;
  // Preserve the normal telemetry cadence. Extra messages expire automatically.
  if(burst && now-started>=12000)burst=false;
  bool regular=now-last>=1000;
  if(regular || (burst && now-lastExtra>=250 && hits!=reported)){
    portENTER_CRITICAL(&sampleMux);
    uint32_t phone=seen,count=hits;
    int rssi=power;
    portEXIT_CRITICAL(&sampleMux);
    uint32_t air=radio,stamp=millis();
    if(regular)last=now;
    lastExtra=now;
    reported=count;
    Serial.printf("%s %d %d %d %u %u %u\n",regular?"DESK1":"FAST1",
      paired?2:until?1:0,scanning,rssi,phone?stamp-phone:UINT32_MAX,air?stamp-air:UINT32_MAX,count);
  }
  delay(15);
}
