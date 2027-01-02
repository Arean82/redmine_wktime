$(function(){
  if($('#wk-loc-map-picker').length === 0){
    getGeoLocation();
  }
});

function getGeoLocation(){
  if(navigator.geolocation) {
    navigator.geolocation.getCurrentPosition(success, error, {
      enableHighAccuracy: false, timeout: 10000, maximumAge: 15000
    });
  } else {
    error();
  }
}

function success(position) {
  window.myLongitude = position.coords.longitude;
  window.myLatitude = position.coords.latitude;
  if($('#wk-loc-map-picker').length > 0){ return; }
  if($('#mapContainer').length > 0){
    if(typeof show_on_map !== 'undefined' && !show_on_map && typeof showMap === 'function'){
      showMap(window.myLongitude, window.myLatitude);
    }
    if(!$('#longitude').val() && !$('#latitude').val()){
      $('#longitude').val(window.myLongitude);
      $('#latitude').val(window.myLatitude);
    }
  }
}

function error(err) {
  if(err) console.log(err);
  if($('#wk-loc-map-picker').length > 0){ return; }
  if($('#mapContainer').length > 0 && typeof showMap === 'function'){
    showMap(0, 0);
  }
}