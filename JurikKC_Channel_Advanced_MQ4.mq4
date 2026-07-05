//+------------------------------------------------------------------+
//|                                    JurikKC_Channel_Advanced_MQ4.mq4 |
//|         Jurik 肯特纳通道 + 分层止盈 + 追踪止损 + 内部文字信号   |
//+------------------------------------------------------------------+
#property copyright "Copyright 2024"
#property link      ""
#property version   "2.00"
#property indicator_chart_window
#property indicator_buffers 6
#property indicator_plots   4

//--- 绘制中轨（灰色线）
#property indicator_label1  "Middle"
#property indicator_type1   DRAW_LINE
#property indicator_color1  Gray
#property indicator_style1  STYLE_SOLID
#property indicator_width1  1

//--- 绘制上轨（蓝色虚线）
#property indicator_label2  "Upper"
#property indicator_type2   DRAW_LINE
#property indicator_color2  DodgerBlue
#property indicator_style2  STYLE_DASH
#property indicator_width2  1

//--- 绘制下轨（蓝色虚线）
#property indicator_label3  "Lower"
#property indicator_type3   DRAW_LINE
#property indicator_color3  DodgerBlue
#property indicator_style3  STYLE_DASH
#property indicator_width3  1

//--- 追踪止损线（橙色点线）
#property indicator_label4  "TrailingStop"
#property indicator_type4   DRAW_LINE
#property indicator_color4  Orange
#property indicator_style4  STYLE_DOT
#property indicator_width4  1

//--- 分层止盈线（绿色点线）
#property indicator_label5  "TakeProfit"
#property indicator_type5   DRAW_LINE
#property indicator_color5  Lime
#property indicator_style5  STYLE_DOT
#property indicator_width5  1

//--- 填色缓冲区
#property indicator_label6  "Fill"
#property indicator_type6   DRAW_FILLING
#property indicator_color6  Green, Red

//--- 输入参数 - 基础参数
input int    JMAPeriod      = 10;          // JMA周期
input double KCMultiplier   = 1.8;         // 通道倍数
input int    ATRPeriod      = 10;          // ATR周期
input int    FontSize       = 18;          // 信号文字大小

//--- 输入参数 - 止损和止盈
input double TrailingStopPercent = 0.5;    // 追踪止损 (倍数ATR的%)
input double TP1Percent          = 0.3;    // 第一层止盈 (倍数ATR的%)
input double TP2Percent          = 0.6;    // 第二层止盈 (倍数ATR的%)
input double TP3Percent          = 1.0;    // 第三层止盈 (倍数ATR的%)
input bool   UseTrailingStop     = true;   // 启用追踪止损
input bool   UseLayeredTP        = true;   // 启用分层止盈

//--- 颜色配置
input color  BuyColor       = Lime;
input color  SellColor      = Red;
input color  CloseBuyColor  = Yellow;
input color  CloseSellColor = Orange;
input bool   ShowSignalText = true;

//--- 缓冲区
double MiddleBuffer[];
double UpperBuffer[];
double LowerBuffer[];
double TrailingStopBuffer[];
double TakeProfitBuffer[];
double FillBuffer[];

//--- 全局变量
string objPrefix = "JurikKC_";
int    lastSignal = 0;                // 0=空闲, 1=多头, -1=空头
datetime lastSignalTime = 0;
string labelName = "JurikKC_Status";

// 追踪止损状态
double entryPrice = 0;                // 入场价格
double highestPrice = 0;              // 最高价格（多头）
double lowestPrice = 0;               // 最低价格（空头）
double currentTrailingStop = 0;       // 当前追踪止损
double currentTakeProfit = 0;         // 当前止盈

// 分层止盈状态
bool tp1Hit = false;                  // 第一层止盈是否触发
bool tp2Hit = false;                  // 第二层止盈是否触发
bool tp3Hit = false;                  // 第三层止盈是否触发

//+------------------------------------------------------------------+
//| 初始化                                                           |
//+------------------------------------------------------------------+
int init()
{
   SetIndexBuffer(0, MiddleBuffer);
   SetIndexLabel(0, "Middle");
   SetIndexStyle(0, DRAW_LINE, STYLE_SOLID, 1, Gray);
   
   SetIndexBuffer(1, UpperBuffer);
   SetIndexLabel(1, "Upper");
   SetIndexStyle(1, DRAW_LINE, STYLE_DASH, 1, DodgerBlue);
   
   SetIndexBuffer(2, LowerBuffer);
   SetIndexLabel(2, "Lower");
   SetIndexStyle(2, DRAW_LINE, STYLE_DASH, 1, DodgerBlue);
   
   SetIndexBuffer(3, TrailingStopBuffer);
   SetIndexLabel(3, "TrailingStop");
   SetIndexStyle(3, DRAW_LINE, STYLE_DOT, 1, Orange);
   
   SetIndexBuffer(4, TakeProfitBuffer);
   SetIndexLabel(4, "TakeProfit");
   SetIndexStyle(4, DRAW_LINE, STYLE_DOT, 1, Lime);
   
   SetIndexBuffer(5, FillBuffer);
   SetIndexLabel(5, "Fill");
   SetIndexStyle(5, DRAW_FILLING, STYLE_SOLID, 0, Green);
   
   IndicatorShortName("Jurik KC Channel Advanced v2.0");
   IndicatorDigits(_Digits);
   
   // 创建状态标签
   if(ObjectFind(labelName) < 0) {
      ObjectCreate(labelName, OBJ_LABEL, 0, 0, 0);
      ObjectSet(labelName, OBJPROP_CORNER, 0);
      ObjectSet(labelName, OBJPROP_XDISTANCE, 10);
      ObjectSet(labelName, OBJPROP_YDISTANCE, 30);
      ObjectSetText(labelName, "等待信号", FontSize+4, "Arial Bold", White);
   }
   
   return(0);
}

//+------------------------------------------------------------------+
//| 反初始化                                                         |
//+------------------------------------------------------------------+
int deinit()
{
   ObjectsDeleteAll(0, OBJ_TEXT);
   ObjectDelete(labelName);
   return(0);
}

//+------------------------------------------------------------------+
//| 更新追踪止损（多头）                                             |
//+------------------------------------------------------------------+
void UpdateTrailingStopLong(double price, double atrValue, double atrMultiplier)
{
   if(lastSignal != 1) return;
   
   if(!UseTrailingStop) {
      currentTrailingStop = entryPrice - atrValue * atrMultiplier;
      return;
   }
   
   // 追踪止损点：以最高价下方追踪
   double newStop = highestPrice - atrValue * atrMultiplier * (TrailingStopPercent / 100.0);
   
   // 只允许止损上移，不允许下移
   if(newStop > currentTrailingStop) {
      currentTrailingStop = newStop;
   }
   
   // 更新最高价
   if(price > highestPrice) {
      highestPrice = price;
   }
}

//+------------------------------------------------------------------+
//| 更新追踪止损（空头）                                             |
//+------------------------------------------------------------------+
void UpdateTrailingStopShort(double price, double atrValue, double atrMultiplier)
{
   if(lastSignal != -1) return;
   
   if(!UseTrailingStop) {
      currentTrailingStop = entryPrice + atrValue * atrMultiplier;
      return;
   }
   
   // 追踪止损点：以最低价上方追踪
   double newStop = lowestPrice + atrValue * atrMultiplier * (TrailingStopPercent / 100.0);
   
   // 只允许止损下移，不允许上移
   if(newStop < currentTrailingStop) {
      currentTrailingStop = newStop;
   }
   
   // 更新最低价
   if(price < lowestPrice) {
      lowestPrice = price;
   }
}

//+------------------------------------------------------------------+
//| 计算分层止盈（多头）                                             |
//+------------------------------------------------------------------+
string CheckLayeredTakeProfitLong(double price, double atrValue, double atrMultiplier)
{
   if(lastSignal != 1 || !UseLayeredTP) return "";
   
   double tp1Lvl = entryPrice + atrValue * atrMultiplier * (TP1Percent / 100.0);
   double tp2Lvl = entryPrice + atrValue * atrMultiplier * (TP2Percent / 100.0);
   double tp3Lvl = entryPrice + atrValue * atrMultiplier * (TP3Percent / 100.0);
   
   // 检查三层止盈
   if(price >= tp3Lvl && !tp3Hit) {
      tp1Hit = tp2Hit = tp3Hit = true;
      lastSignal = 0;
      return "多头全部止盈";
   }
   
   if(price >= tp2Lvl && !tp2Hit) {
      tp2Hit = true;
      currentTakeProfit = tp3Lvl;
      return "多头第二层止盈";
   }
   
   if(price >= tp1Lvl && !tp1Hit) {
      tp1Hit = true;
      currentTakeProfit = tp2Lvl;
      return "多头第一层止盈";
   }
   
   return "";
}

//+------------------------------------------------------------------+
//| 计算分层止盈（空头）                                             |
//+------------------------------------------------------------------+
string CheckLayeredTakeProfitShort(double price, double atrValue, double atrMultiplier)
{
   if(lastSignal != -1 || !UseLayeredTP) return "";
   
   double tp1Lvl = entryPrice - atrValue * atrMultiplier * (TP1Percent / 100.0);
   double tp2Lvl = entryPrice - atrValue * atrMultiplier * (TP2Percent / 100.0);
   double tp3Lvl = entryPrice - atrValue * atrMultiplier * (TP3Percent / 100.0);
   
   // 检查三层止盈
   if(price <= tp3Lvl && !tp3Hit) {
      tp1Hit = tp2Hit = tp3Hit = true;
      lastSignal = 0;
      return "空头全部止盈";
   }
   
   if(price <= tp2Lvl && !tp2Hit) {
      tp2Hit = true;
      currentTakeProfit = tp3Lvl;
      return "空头第二层止盈";
   }
   
   if(price <= tp1Lvl && !tp1Hit) {
      tp1Hit = true;
      currentTakeProfit = tp2Lvl;
      return "空头第一层止盈";
   }
   
   return "";
}

//+------------------------------------------------------------------+
//| 检查追踪止损是否触发                                             |
//+------------------------------------------------------------------+
string CheckTrailingStopHit(double price)
{
   if(lastSignal == 1 && price <= currentTrailingStop) {
      return "多头追踪止损";
   }
   if(lastSignal == -1 && price >= currentTrailingStop) {
      return "空头追踪止损";
   }
   return "";
}

//+------------------------------------------------------------------+
//| 绘制信号文字                                                    |
//+------------------------------------------------------------------+
void DrawSignalText(string signal, color clr, datetime signalTime, double signalPrice)
{
   if(!ShowSignalText) return;
   
   string objName = objPrefix + "Signal_" + TimeToStr(signalTime, TIME_DATE|TIME_MINUTES);
   
   ObjectCreate(objName, OBJ_TEXT, 0, signalTime, signalPrice);
   ObjectSetText(objName, signal, FontSize, "Arial Bold", clr);
   ObjectSet(objName, OBJPROP_BACK, false);
}

//+------------------------------------------------------------------+
//| 更新状态标签                                                    |
//+------------------------------------------------------------------+
void UpdateStatusLabel(string signal, color clr, datetime signalTime)
{
   string status = signal + "\n" + TimeToStr(signalTime, TIME_DATE|TIME_HOURS|TIME_MINUTES);
   status = status + "\nEntry: " + DoubleToStr(entryPrice, _Digits);
   status = status + "\nStop: " + DoubleToStr(currentTrailingStop, _Digits);
   status = status + "\nTP: " + DoubleToStr(currentTakeProfit, _Digits);
   
   ObjectSetText(labelName, status, FontSize+4, "Arial Bold", clr);
}

//+------------------------------------------------------------------+
//| 主计算                                                           |
//+------------------------------------------------------------------+
int start()
{
   int bars = Bars - IndicatorCounted();
   if(bars <= JMAPeriod + 10) return(0);
   
   int start_idx = Bars - JMAPeriod - 10;
   if(start_idx < 0) start_idx = 0;
   
   // 计算轨道
   for(int idx = start_idx; idx < Bars; idx++) {
      double ma = iMA(Symbol(), 0, JMAPeriod, 0, MODE_EMA, PRICE_CLOSE, idx);
      double atrVal = iATR(Symbol(), 0, ATRPeriod, idx);
      
      MiddleBuffer[idx] = ma;
      
      if(atrVal > 0) {
         UpperBuffer[idx] = ma + atrVal * KCMultiplier;
         LowerBuffer[idx] = ma - atrVal * KCMultiplier;
         FillBuffer[idx] = UpperBuffer[idx];
      } else {
         UpperBuffer[idx] = ma;
         LowerBuffer[idx] = ma;
         FillBuffer[idx] = ma;
      }
      
      // 绘制止损和止盈线
      if(lastSignal == 1) {
         TrailingStopBuffer[idx] = currentTrailingStop;
         TakeProfitBuffer[idx] = currentTakeProfit;
      } else if(lastSignal == -1) {
         TrailingStopBuffer[idx] = currentTrailingStop;
         TakeProfitBuffer[idx] = currentTakeProfit;
      }
   }
   
   // 处理最新K线
   int i = 0;
   double mid = MiddleBuffer[i];
   double upper = UpperBuffer[i];
   double lower = LowerBuffer[i];
   double price = Close[i];
   double atrVal = iATR(Symbol(), 0, ATRPeriod, i);
   datetime t = Time[i];
   double atrMul = KCMultiplier;
   
   if(mid <= 0 || upper <= 0 || lower <= 0 || atrVal <= 0) return(0);
   
   string signal = "";
   color clr = White;
   int newSignal = lastSignal;
   
   // ===== 1. 检查追踪止损是否触发 =====
   string stopSignal = CheckTrailingStopHit(price);
   if(stopSignal != "") {
      signal = stopSignal;
      clr = (lastSignal == 1) ? CloseBuyColor : CloseSellColor;
      newSignal = 0;
      tp1Hit = tp2Hit = tp3Hit = false;
   }
   // ===== 2. 检查分层止盈 =====
   else if(lastSignal == 1) {
      string tpSig = CheckLayeredTakeProfitLong(price, atrVal, atrMul);
      if(tpSig != "") {
         signal = tpSig;
         clr = CloseBuyColor;
         if(tpSig == "多头全部止盈") {
            newSignal = 0;
            tp1Hit = tp2Hit = tp3Hit = false;
         }
      } else {
         UpdateTrailingStopLong(price, atrVal, atrMul);
      }
   }
   else if(lastSignal == -1) {
      string tpSig2 = CheckLayeredTakeProfitShort(price, atrVal, atrMul);
      if(tpSig2 != "") {
         signal = tpSig2;
         clr = CloseSellColor;
         if(tpSig2 == "空头全部止盈") {
            newSignal = 0;
            tp1Hit = tp2Hit = tp3Hit = false;
         }
      } else {
         UpdateTrailingStopShort(price, atrVal, atrMul);
      }
   }
   // ===== 3. 原始入场信号 =====
   else if(price > upper && t != lastSignalTime) {
      signal = "多";
      clr = BuyColor;
      newSignal = 1;
      entryPrice = price;
      highestPrice = price;
      currentTrailingStop = entryPrice - atrVal * atrMul;
      currentTakeProfit = entryPrice + atrVal * atrMul * (TP1Percent / 100.0);
      tp1Hit = tp2Hit = tp3Hit = false;
   }
   else if(price < lower && t != lastSignalTime) {
      signal = "空";
      clr = SellColor;
      newSignal = -1;
      entryPrice = price;
      lowestPrice = price;
      currentTrailingStop = entryPrice + atrVal * atrMul;
      currentTakeProfit = entryPrice - atrVal * atrMul * (TP1Percent / 100.0);
      tp1Hit = tp2Hit = tp3Hit = false;
   }
   
   // 执行信号
   if(signal != "" && t != lastSignalTime) {
      UpdateStatusLabel(signal, clr, t);
      DrawSignalText(signal, clr, t, price);
      lastSignal = newSignal;
      lastSignalTime = t;
   }
   
   return(0);
}
//+------------------------------------------------------------------+
